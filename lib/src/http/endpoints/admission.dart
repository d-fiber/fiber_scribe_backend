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

part of '../runtime.dart';

/// What a call must pass before an endpoint runs: the quota of failed
/// proofs of its address, the proof of the caller its route allows, and
/// the rate limit of the route, in that order, decided by the engine.
///
/// The order is what keeps each check cheap for the next: an address
/// already past its [UnprovenQuota] is refused before any secret or
/// signature it carries is checked, and a caller is proven before the
/// rate limit counts it, so that the call counts on its account rather
/// than on its address. The engine decides it whole, on the counter of
/// [RateLimiter.counter]; this class hands it what only the request knows,
/// and runs [Endpoint.verify] when the engine asks for the signature of a
/// webhook. [Endpoints] builds one for each call.
///
/// ```dart
/// final admission = _Admission(endpoint, context);
/// if (await admission.refusal() case final refused?) return refused;
/// ```
final class _Admission {
  /// The admission of a call of [_endpoint], whose request is [_context].
  _Admission(this._endpoint, this._context);

  /// The endpoint the call is for.
  final Endpoint<Object?> _endpoint;

  /// The context of the request.
  final RequestContext _context;

  /// The `429` that refuses the call, or the `503` while the limiter
  /// cannot count it, or null when it may go on.
  ///
  /// Throws a [Refusal.unauthenticated], a `401`, for a caller that does
  /// not prove the kind its route allows, and what [Endpoint.verify]
  /// throws for a webhook, such as a [Refusal.tooLarge], a `413`, for a
  /// body over its bound.
  ///
  /// A route open to anyone without a rate limit has nothing to decide,
  /// and asks nothing of the engine.
  Future<Response?> refusal() async {
    final allowed = _endpoint.caller;
    final rule = _endpoint.rateLimit;
    if (allowed == AllowedCaller.anonymous && rule == null) return null;
    final scope = RequestScope.current;
    Future<AdmissionOutcome> ask(AdmissionStage stage) => admit(
      RateLimiter.counter,
      caller: AdmittedCaller.values[allowed.index],
      stage: stage,
      identified: scope?.isIdentified ?? false,
      address: scope?.ip,
      account: switch (scope?.caller) {
        AuthenticatedCaller(:final id) => id,
        _ => null,
      },
      secret: allowed == AllowedCaller.service ? Environment.lookup<String>('INTERNAL_SECRET') : null,
      presented: allowed == AllowedCaller.service ? _context.request.headers['x-internal-secret'] : null,
      rule: rule?.counted,
    );
    var outcome = await ask(AdmissionStage.start);
    if (outcome is AdmissionVerify) {
      Refusal? refused;
      AdmissionStage stage;
      try {
        stage = await _endpoint.verify(_context) ? AdmissionStage.verified : AdmissionStage.unverified;
      } on Refusal catch (refusal) {
        if (refusal.kind != RefusalKind.unauthenticated) rethrow;
        refused = refusal;
        stage = AdmissionStage.refused;
      }
      outcome = await ask(stage);
      if (outcome is AdmissionRethrow && refused != null) throw refused;
    }
    switch (outcome) {
      case AdmissionPass(:final proven?) when scope != null && !scope.isIdentified:
        scope.identify(proven == AdmittedCaller.service ? Caller.service : Caller.webhook);
        return null;
      case AdmissionRefused():
        return _refusalOf(outcome);
      case AdmissionUnauthenticated(:final message):
        throw Refusal.unauthenticated(message);
      case AdmissionPass() || AdmissionRethrow() || AdmissionVerify():
        return null;
    }
  }
}

/// The `429` of [ip] when it is past the [UnprovenQuota], with the
/// `Retry-After` of its block, or null while a proof of it may be checked.
///
/// While Valkey cannot count, the quota fails closed and every address is
/// refused with a `503` and the same `Retry-After`: the client is told the
/// server cannot check a proof now, not that it guessed too often.
///
/// `Endpoints` asks it before checking a secret or a signature, and the
/// authentication middlewares before checking a token, so both refuse an
/// address the same way.
///
/// ```dart
/// if (await unprovenRefusal(scope.ip) case final refused?) return refused;
/// ```
@internal
Future<Response?> unprovenRefusal(String? ip) {
  return _quota(UnprovenQuotaStep.block, ip);
}

/// The `429` of [ip] when it is past the [UnprovenQuota], or null once a
/// proof of it is counted ahead of its check by [UnprovenQuota.reserve].
///
/// It answers like [unprovenRefusal], for a proof that a burst could
/// guess, a password: the caller gives the count back by
/// [UnprovenQuota.release] once the proof holds.
///
/// ```dart
/// if (await unprovenReservation(scope.ip) case final refused?) return refused;
/// ```
@internal
Future<Response?> unprovenReservation(String? ip) {
  return _quota(UnprovenQuotaStep.reserve, ip);
}

/// The response to a call the engine refused: a `429` saying its message,
/// or a `503` when the limiter could not count, each with a `Retry-After`
/// header that says the wait in whole seconds.
Response _refusalOf(AdmissionRefused refused) {
  final refusal = refused.unavailable
      ? Refusal.unavailable(refused.message, retryAfter: refused.retryAfter)
      : Refusal.tooManyRequests(refused.message, retryAfter: refused.retryAfter);
  return Failure(refusal).toResponse();
}

/// The response the engine decides when it applies [step] to the quota of
/// failed proofs of [ip]: a `429` for an address past it, a `503` while it
/// cannot be counted, or null.
Future<Response?> _quota(UnprovenQuotaStep step, String? ip) async => switch (await unprovenQuota(
  RateLimiter.counter,
  step,
  ip,
)) {
  final AdmissionRefused refused => _refusalOf(refused),
  _ => null,
};
