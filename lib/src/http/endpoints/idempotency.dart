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

/// The writes a caller sent with an `Idempotency-Key`, and the answer each
/// got, kept in Valkey so every instance gives the same one.
///
/// A client that sent a write and lost its answer, to a dropped connection
/// or a timeout, cannot know whether it was done; sending it again could
/// create a second order. With the same `Idempotency-Key` header, the
/// second send gets the answer of the first, marked `Idempotent-Replayed:
/// true`, and the route does not run again. A key is the caller's own: it
/// is stored under the account the request proved, or its address, so one
/// client never reads the answer of another, and under the method and the
/// path, so a key reused on another route runs it. The Valkey key starts
/// with the `prefix` of `VALKEY_URL`, so two deployments that share a
/// database never replay each other's answers. The key, the entries and
/// their reading are written by the services of `scribe/core`
/// (`IdempotencyKeys`), the same for a TypeScript instance of the fleet,
/// and taking a key reads its entry in the same call.
///
/// A write is under way while the route runs, for at most five minutes,
/// then remembered for a day with its answer,
/// or forgotten when the route answered 500 or more, an answer over
/// [maxStoredBytes], or a stream, which is sent as it comes, so the next
/// send runs it. A second send while the
/// first runs gets a 409, and so does a key reused with another body,
/// whatever its type: the body is read whole, within the bound of the
/// route, and hashed as it came, then handed to the route, which runs in
/// [context]. Without Valkey, the header is not read, and every send runs
/// the route.
///
/// ```dart
/// final ledger = await _IdempotencyLedger.of(context, 'POST');
/// if (ledger == null) return endpoint._run(context);
/// return ledger.answer(() => _resultOf(endpoint, ledger.context));
/// ```
final class _IdempotencyLedger {
  /// The entry [key] of a write whose body hashes to [fingerprint], whose
  /// route runs in [context].
  _IdempotencyLedger._(this.key, this.fingerprint, this.context);

  /// The largest answer remembered, 1 MiB; a larger one runs again.
  static const maxStoredBytes = 1024 * 1024;

  /// The longest key a client may send, 255 characters.
  static const maxKeyLength = 255;

  /// The Valkey key of this write.
  final String key;

  /// The SHA-256 of the body of the request, as the client sent it.
  final String fingerprint;

  /// The context the route runs in: the one the ledger was made for, with
  /// the body it read whole handed on to the route.
  final RequestContext context;

  /// The answers kept in Valkey, through the services.
  static IdempotencyKeys get _keys => IdempotencyKeys(Valkey.client);

  /// The ledger entry of the write of [context], or null when it carries
  /// no `Idempotency-Key`, when [method] does not write, or when Valkey is
  /// not open.
  ///
  /// Throws a [Refusal.invalid] for a key that is empty or over
  /// [maxKeyLength] characters.
  static Future<_IdempotencyLedger?> of(
    RequestContext context,
    String method,
  ) async {
    if (!const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method)) {
      return null;
    }
    final presented = context.request.headers['idempotency-key'];
    if (presented == null || !Valkey.isOpen) return null;
    if (presented.isEmpty || presented.length > maxKeyLength) {
      throw const Refusal.invalid(
        'An Idempotency-Key is 1 to $maxKeyLength characters.',
        field: 'Idempotency-Key',
      );
    }
    final scope = RequestScope.current;
    final account = switch (scope?.caller) {
      AuthenticatedCaller(:final id) => id,
      _ => null,
    };
    final uri = context.request.uri;
    final key = _keys.keyOf(
      prefix: Valkey.client.url.prefix,
      account: account,
      address:
          scope?.ip ?? context.request.connectionInfo.remoteAddress.address,
      method: method,
      target: '${uri.path}?${uri.query}',
      presented: presented,
    );
    final (fingerprint, routed) = await _fingerprintOf(context);
    return _IdempotencyLedger._(key, fingerprint, routed);
  }

  /// The SHA-256 of the body of the request of [context], and the context
  /// the route then runs in.
  ///
  /// The bytes are hashed as they came, whatever the content type: a key
  /// sent again with another file is a 409 like one sent with another
  /// JSON. They are read whole within the [Endpoint.maxBodyBytes] and the
  /// [Endpoint.bodyTimeout] of the route, a 413 or a 400 past them, so a
  /// send with this header holds its body in memory, up to that bound,
  /// before the route runs; the route reads it from a copy of the request
  /// ([Request._withBody]). A body a middleware already read as text is
  /// hashed as that text in UTF-8, and one it read as a stream, which the
  /// route cannot read either, as an empty body.
  ///
  /// Throws a [Refusal.tooLarge] for a body over the bound of the route,
  /// and a [Refusal.invalid] for one that does not arrive in time.
  static Future<(String, RequestContext)> _fingerprintOf(
    RequestContext context,
  ) async {
    final request = context.request;
    if (request._keptText case final kept?) {
      return ('${sha256.convert(utf8.encode(await kept.future))}', context);
    }
    if (!request._source.carriesBody || request._source.bodyTaken) {
      return ('${sha256.convert(const [])}', context);
    }
    final maxBytes = request._maxBodyBytes ?? Request.defaultMaxBodyBytes;
    if (request._declaredOver(maxBytes)) throw _tooLarge(maxBytes);
    final bytes = await _gathered(
      request._takeBody(),
      maxBytes,
      request._bodyTimeout ?? Request.defaultBodyTimeout,
    );
    return (
      '${sha256.convert(bytes)}',
      RequestContext._sharing(request._withBody(bytes), context._state),
    );
  }

  /// The answer of the write, running [run] when this is its first send.
  ///
  /// Throws a [Refusal.conflict] while another send of the same write
  /// runs, or when the key was used with another body.
  Future<Response> answer(Future<Response> Function() run) async {
    switch (await _keys.take(key, fingerprint)) {
      case IdempotencyTaken():
        break;
      case IdempotencyOtherBody():
        throw const Refusal.conflict(
          'This Idempotency-Key was sent with another body.',
        );
      case IdempotencyReplay(:final status, :final headers, :final answer):
        final replayed = <String, List<String>>{};
        for (final (name, value) in headers) {
          (replayed[name] ??= []).add(value);
        }
        return Response.bytes(
          statusCode: status,
          body: answer,
          headers: <String, Object>{
            ...replayed,
            'idempotent-replayed': 'true',
          },
        );
      case IdempotencyHandling():
        throw const Refusal.conflict(
          'A request with this Idempotency-Key is being handled.',
        );
    }
    final Response response;
    try {
      response = await run();
    } on Object {
      await _keys.forget(key);
      rethrow;
    }
    return _settle(response);
  }

  /// [response], remembered when it is below 500 and its body, known
  /// before it is read, is at most [maxStoredBytes], forgotten otherwise.
  ///
  /// A body whose length is not known is a stream the route writes as it
  /// goes, server-sent events or an export say, which may be large or
  /// never end: gathering it to keep it would hold all of it in memory
  /// before the client got its first byte, so it is sent as it comes and
  /// the next send runs the route again, as for an answer too large.
  /// Every header keeps all its values, so two `Set-Cookie` stay two
  /// cookies; none of them is kept for a replay.
  Future<Response> _settle(Response response) async {
    final length = response._body.contentLength;
    if (response.statusCode >= 500 ||
        length == null ||
        length > maxStoredBytes) {
      await _keys.forget(key);
      return response;
    }
    final builder = BytesBuilder(copy: false);
    await response.bytes().forEach(builder.add);
    final bytes = builder.takeBytes();
    await _keys.settle(
      key,
      fingerprint,
      status: response.statusCode,
      headers: [
        for (final MapEntry(:key, :value) in response._headers.entries)
          if (key.toLowerCase() != 'set-cookie')
            for (final each in value) (key, each),
      ],
      answer: bytes,
    );
    return Response.bytes(
      statusCode: response.statusCode,
      body: bytes,
      headers: response._headers,
    );
  }
}
