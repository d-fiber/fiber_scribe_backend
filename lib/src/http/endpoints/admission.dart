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
/// the rate limit of the route, in that order.
///
/// The order is what keeps each check cheap for the next: an address
/// already past its [UnprovenQuota] is refused before any secret or
/// signature it carries is checked, and a caller is proven before the
/// rate limit counts it, so that the call counts on its account rather
/// than on its address. [Endpoints] builds one for each call.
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
  /// not prove the kind its route allows, and a [Refusal.tooLarge], a
  /// `413`, for a webhook whose body is over its bound.
  ///
  /// A route open to anonymous callers has nothing to prove, so it goes
  /// straight to the rate limit, without waiting on the two steps before.
  Future<Response?> refusal() async {
    if (_endpoint.caller != AllowedCaller.anonymous) {
      if (await _unproven() case final refused?) return refused;
      await _proveCharging();
    }
    return _limited();
  }

  /// The `429` of an address past the [UnprovenQuota], or its `503` while
  /// Valkey cannot count, for an endpoint whose caller must prove itself
  /// and has not yet, or null.
  ///
  /// A caller a middleware already proved never asks: no proof of it can
  /// fail here.
  Future<Response?> _unproven() async {
    final scope = RequestScope.current;
    if (scope?.isIdentified ?? false) return null;
    return unprovenRefusal(scope?.ip);
  }

  /// [_prove], charging the [UnprovenQuota] of the address when a proof
  /// the request [_presents] fails; a refusal of another kind, a body too
  /// large for a webhook to read, is not a failed proof.
  Future<void> _proveCharging() async {
    try {
      await _prove();
    } on Refusal catch (refusal) {
      if (refusal.kind == RefusalKind.unauthenticated && _presents) {
        await UnprovenQuota.charge(RequestScope.current?.ip);
      }
      rethrow;
    }
  }

  /// Whether the request presents a proof this admission checks, so that
  /// its failure is a guess worth charging.
  ///
  /// A service presents one when it sends `x-internal-secret`, and a
  /// webhook always does, since only [Endpoint.verify] knows where its
  /// sender puts the signature. An account is proven by a middleware
  /// before the endpoint, which charges the credentials it refused, so a
  /// route for accounts reached without one presents nothing here: a
  /// signed-out page that keeps calling it costs its address nothing.
  bool get _presents => switch (_endpoint.caller) {
    AllowedCaller.service => _context.request.headers.containsKey(
      'x-internal-secret',
    ),
    AllowedCaller.webhook => true,
    AllowedCaller.anonymous || AllowedCaller.authenticated => false,
  };

  /// Proves that the caller is the [Endpoint.caller] of the endpoint, and
  /// records a service or a webhook in the request scope.
  ///
  /// An account counts when a middleware already recorded one, a service
  /// when it carries the internal secret, a webhook when
  /// [Endpoint.verify] accepts its signature. Throws a
  /// [Refusal.unauthenticated] otherwise.
  Future<void> _prove() async {
    final allowed = _endpoint.caller;
    final scope = RequestScope.current;
    final proven = switch (allowed) {
      AllowedCaller.anonymous => null,
      AllowedCaller.authenticated when scope?.caller is AuthenticatedCaller =>
        null,
      AllowedCaller.service when _provesService() => Caller.service,
      AllowedCaller.webhook when await _endpoint.verify(_context) =>
        Caller.webhook,
      _ => throw Refusal.unauthenticated(
        'This route allows ${allowed.name} callers only.',
      ),
    };
    if (proven != null && scope != null && !scope.isIdentified) {
      scope.identify(proven);
    }
  }

  /// Whether the request carries the secret of the `INTERNAL_SECRET`
  /// variable in its `x-internal-secret` header; never without an open
  /// [Environment] or without the variable.
  bool _provesService() {
    final secret = Environment.lookup<String>('INTERNAL_SECRET');
    final presented = _context.request.headers['x-internal-secret'];
    return secret != null && presented != null && sameSecret(secret, presented);
  }

  /// The `429` of a call past the [Endpoint.rateLimit] of the endpoint,
  /// the `503` of a limit that fails closed while Valkey cannot count, or
  /// null when the call may go on.
  ///
  /// The call is counted on the account of the caller when it proved one,
  /// and on its address otherwise; the `Retry-After` header says, in whole
  /// seconds, when the caller may call again.
  Future<Response?> _limited() async {
    final limit = _endpoint.rateLimit;
    if (limit == null) return null;
    final scope = RequestScope.current;
    final bucket = switch (scope?.caller) {
      AuthenticatedCaller(:final id) => RateBucket.account(id),
      _ => RateBucket.address(scope?.ip),
    };
    final decision = await RateLimiter.port(limit, bucket);
    if (decision is! Limited) return null;
    return _refusalOf(decision, 'Too many calls; try again later.');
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
Future<Response?> unprovenRefusal(String? ip) async {
  final block = await UnprovenQuota.blockOf(ip);
  if (block == null) return null;
  return _refusalOf(
    block,
    'Too many failed proofs from this address; try again later.',
  );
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
Future<Response?> unprovenReservation(String? ip) async {
  final block = await UnprovenQuota.reserve(ip);
  if (block == null) return null;
  return _refusalOf(
    block,
    'Too many failed proofs from this address; try again later.',
  );
}

/// The response to a call [decision] refuses: a `429` saying [tooMany] for
/// a caller over its limit, or a `503` when the limiter could not count,
/// each with a `Retry-After` header that says the wait in whole seconds.
Response _refusalOf(Limited decision, String tooMany) {
  final wait = decision.retryAfter;
  final refusal = decision.unavailable
      ? Refusal.unavailable(_cannotCount, retryAfter: wait)
      : Refusal.tooManyRequests(tooMany, retryAfter: wait);
  return Failure(refusal).toResponse();
}

/// The message of a call refused while the limiter cannot count it.
const _cannotCount = 'The server cannot check this call now; try again later.';
