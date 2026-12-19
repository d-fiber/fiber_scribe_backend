// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

part of '../../runtime.dart';

/// The base of a class answering the `POST` requests a webhook sender
/// makes, whose body is a [T], checked against the [signature] of the
/// sender before anything else.
///
/// Anyone can post to the address of a webhook, so a route that takes
/// one as true without checking it lets anyone fake a payment or a sign-up.
/// A [Webhook] states how its sender signs, with [signature], and scribe
/// checks it before the body is decoded: a request whose signature is
/// missing, wrong or too old is answered `401`, and [call] never sees it.
/// The route then reads [RequestContext.body] like a [Post] does; a body
/// that does not fit [T] is answered `400`. The caller is
/// [AllowedCaller.webhook], which a [Webhook] cannot change.
///
/// A sender delivers the same event again when it saw no answer in time,
/// so a [Webhook] skips a delivery it already handled, by the identifier
/// [WebhookSignature.deliveryOf] reads (`webhook-id` for Standard
/// Webhooks, the `id` header of an HMAC of one's own). The first delivery
/// takes the identifier in Valkey for [handlingFor]; once [call] answered
/// below 500, or refused with a [Refusal] below 500, the identifier is
/// kept as handled for [rememberFor], and a later delivery gets a `200`
/// without [call] running. A `500` or an exception gives the identifier
/// back, so the retry the sender makes is handled. A delivery that comes
/// while the first is still being handled gets a `409`, which the sender
/// retries, rather than an acknowledgement for work that may still fail.
/// The keys live in Valkey only, `<prefix>scribe:webhook:<secret>:<digest>`
/// after the `prefix` of `VALKEY_URL`, and a move of the server to another
/// target forgets them, at the cost of handling again a retry that arrives
/// during the move.
///
/// A sender that signs another way than [WebhookSignature] knows is
/// served by a [Post] whose `caller` is [AllowedCaller.webhook] and which
/// overrides [verify].
///
/// ```dart
/// // backend/lib/hooks/resend.dart
/// class ResendEvents extends Webhook<EmailEvent> {
///   @override
///   WebhookSignature get signature =>
///       const WebhookSignature.standard('RESEND_WEBHOOK_SECRET');
///
///   @override
///   Future<Result> call(RequestContext<EmailEvent> context) async {
///     await recordDelivery(context.body);
///     return const Ok(null);
///   }
/// }
/// ```
abstract class Webhook<T> extends _BodyEndpoint<T> {
  /// A webhook endpoint.
  const Webhook();

  @override
  HttpMethod get method => HttpMethod.post;

  @override
  @nonVirtual
  AllowedCaller get caller => AllowedCaller.webhook;

  /// How the sender signs each request, and the variable that holds its
  /// secret.
  WebhookSignature get signature;

  /// How long a handled delivery is remembered, seven days unless a route
  /// overrides it, which covers the retries of the senders that follow
  /// Standard Webhooks.
  Duration get rememberFor => const Duration(days: 7);

  /// How long a delivery stays taken while [call] handles it, five
  /// minutes: a server that stops in the middle gives it back that late.
  static const handlingFor = Duration(minutes: 5);

  /// Answers the request of [context] once per delivery: a delivery
  /// already handled gets a `200` without [call], one being handled a
  /// `409`. A request whose signature names no delivery runs every time.
  @override
  Future<Result> _run(RequestContext context) async {
    final delivery = signature.deliveryOf(context.request.headers);
    if (delivery == null) return super._run(context);
    final signed = signature.signsDelivery ? delivery : '$delivery\n${await context.request.body()}';
    final ledger = _DeliveryLedger(signature, signed);
    switch (await ledger.claim(handlingFor)) {
      case WebhookDeliveryClaim.handled:
        return const Ok(null);
      case WebhookDeliveryClaim.handling:
        throw const Refusal.conflict('This delivery is being handled.');
      case WebhookDeliveryClaim.taken:
        return _runTaken(context, ledger);
    }
  }

  /// Runs the route for the delivery of [context], which [ledger] took,
  /// then settles it with the status of the answer.
  ///
  /// Once [call] answered, its answer is sent even when Valkey fails to
  /// mark the delivery handled: the work is done, and a 500 would make the
  /// sender deliver it again. The failure is logged as an error of
  /// `http:webhook`, the key in `delivery`, its text masked as every line
  /// of the [Logger] is, since the error of a Valkey client may quote its
  /// address and password; the delivery then stays taken for
  /// [handlingFor], so a redelivery in that time gets a 409, and a later
  /// one runs again.
  Future<Result> _runTaken(
    RequestContext context,
    _DeliveryLedger ledger,
  ) async {
    final int status;
    final Result result;
    try {
      result = await super._run(context);
      status = _statusOf(result);
    } on Refusal catch (refusal) {
      await ledger.settle(refusal.kind.statusCode, rememberFor);
      rethrow;
    } on Object {
      await ledger.settle(500, rememberFor);
      rethrow;
    }
    try {
      await ledger.settle(status, rememberFor);
    } on ValkeyException catch (error, stackTrace) {
      _webhookLog.error(
        'a webhook delivery was handled but could not be marked',
        fields: {
          'delivery': ledger.key,
          'handling_minutes': handlingFor.inMinutes,
        },
        error: error,
        stackTrace: stackTrace,
      );
    }
    return result;
  }

  /// Whether the request of [context] carries [signature], checked now.
  ///
  /// What costs nothing comes first: a request without the headers of the
  /// signature, or a server without its secret, is refused before the
  /// body is read, so unsigned traffic holds no memory. The body is then
  /// read within [maxBodyBytes], a 413 past it, and a body that is not
  /// text in its charset fails the check, a 401, rather than the server.
  @override
  @nonVirtual
  Future<bool> verify(RequestContext context) async {
    final headers = context.request.headers;
    if (!signature.presentIn(headers)) return false;
    final String body;
    try {
      body = await context.request.body();
    } on Refusal catch (refusal) {
      if (refusal.kind == RefusalKind.tooLarge) rethrow;
      return false;
    }
    return signature.verifies(headers, body, DateTime.now());
  }
}

/// The log of the deliveries a [Webhook] could not mark as handled.
const _webhookLog = Logger('http:webhook');

/// The status [result] answers with.
int _statusOf(Result result) => switch (result) {
  Ok(:final status) => status,
  Failure(:final refusal) => refusal.kind.statusCode,
  final Response response => response.statusCode,
};
