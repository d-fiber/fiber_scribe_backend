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

import 'package:scribe/src/types/values/clock.dart';

/// A value fetched with its expiration, such as a token or temporary
/// credentials, and its expiration, or null for a value that never expires.
typedef ExpiringValue<T> = ({T value, DateTime? expiration});

/// A value kept until shortly before it expires, then fetched again, by
/// one call at a time.
///
/// AWS hands a container temporary credentials, and Google an access
/// token, each valid for a while. Fetching on every request would add a
/// round trip to each one and flood the endpoint; keeping the value past
/// its expiration would sign requests the provider refuses. The value is
/// fetched again [renewal] before it expires, and callers that ask while a
/// fetch is under way share it, so a burst of requests fetches once.
///
/// ```dart
/// final token = RenewingValue<String>(
///   () async => (value: await fetch(), expiration: Clock.now().add(hour)),
///   renewal: const Duration(minutes: 1),
/// );
/// await token.current(); // fetched once, then kept
/// ```
final class RenewingValue<T extends Object> {
  /// A value fetched by the function given, renewed [renewal] before it
  /// expires.
  RenewingValue(this._fetch, {required this.renewal});

  /// How long before its expiration the value is fetched again.
  final Duration renewal;

  /// What fetches the value and its expiration.
  final Future<ExpiringValue<T>> Function() _fetch;

  /// The value fetched last, or null before the first fetch.
  ExpiringValue<T>? _kept;

  /// The fetch under way, which every caller waits on.
  Future<T>? _pending;

  /// The value, fetched when there is none yet or when it expires within
  /// [renewal].
  ///
  /// A fetch that fails while the value kept has not expired yet answers
  /// that value: the endpoint may be down for a moment, and the value still
  /// works until its expiration. Otherwise throws what the fetch throws; a
  /// failed fetch is tried again at the next call.
  Future<T> current() async {
    final kept = _kept;
    if (kept != null && !_expiring(kept.expiration)) return kept.value;
    try {
      return await (_pending ??= _renew().whenComplete(() => _pending = null));
    } on Object {
      if (kept != null && _valid(kept.expiration)) return kept.value;
      rethrow;
    }
  }

  /// Whether a value expiring at [expiration] must be fetched again now.
  bool _expiring(DateTime? expiration) =>
      expiration != null && !Clock.now().isBefore(expiration.subtract(renewal));

  /// Whether a value expiring at [expiration] still works now.
  bool _valid(DateTime? expiration) =>
      expiration == null || Clock.now().isBefore(expiration);

  /// Fetches the value and keeps it.
  Future<T> _renew() async {
    final fetched = await _fetch();
    _kept = fetched;
    return fetched.value;
  }
}
