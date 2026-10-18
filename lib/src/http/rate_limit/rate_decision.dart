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

/// What a rate limiter answers for one call.
sealed class RateDecision {
  /// A decision, built as an [Allowed] or a [Limited].
  const RateDecision();
}

/// A call inside its limit.
final class Allowed extends RateDecision {
  /// A decision leaving [remaining] calls in the burst.
  const Allowed(this.remaining);

  /// How many calls the caller may still make in this burst.
  final int remaining;
}

/// A call over its limit, or a call a limit that fails closed refuses
/// because it cannot count it.
///
/// The two refusals ask the caller to wait, but only the first is the
/// caller's doing: a route answers it `429`, and the second, which
/// [unavailable] marks, `503`, so a client and a dashboard tell a caller
/// that calls too often from a server whose counters are out.
///
/// ```dart
/// switch (await RateLimiter.port(limit, bucket)) {
///   case Limited(unavailable: true):
///     // Valkey is out: 503 with Retry-After.
///   case Limited(:final retryAfter):
///     // Over the limit: 429 with Retry-After.
///   case Allowed():
///     // Go on.
/// }
/// ```
final class Limited extends RateDecision {
  /// A decision telling a caller over its limit to come back after
  /// [retryAfter].
  const Limited(this.retryAfter) : unavailable = false;

  /// A decision telling the caller to come back after [retryAfter],
  /// because the limiter could not count the call and its limit fails
  /// closed.
  const Limited.unavailable(this.retryAfter) : unavailable = true;

  /// How long the caller has to wait before calling again.
  final Duration retryAfter;

  /// Whether the call is refused because the limiter could not count it,
  /// Valkey being out, rather than because it is over its limit.
  final bool unavailable;
}
