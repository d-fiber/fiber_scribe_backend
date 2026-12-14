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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_capability.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/server/capabilities/capability.dart';

/// Valkey, with the rate limiter and the cache built on it: what every
/// server opens first, since the others lean on it.
///
/// It opens Valkey with `VALKEY_URL`, trusting the authority of
/// `VALKEY_CA_CERT` when set, its pool divided among the isolates, then
/// the rate limiter and the cache, the keys of the cache under the
/// `prefix` of `VALKEY_URL`.
///
/// ```dart
/// await const ValkeyOpening().open(opening); // always true
/// ```
@internal
final class ValkeyOpening implements Capability {
  /// The opening of Valkey, which holds nothing.
  const ValkeyOpening();

  @override
  String get name => 'valkey';

  @override
  Future<bool> open(CapabilityOpening opening) async {
    final environment = opening.environment;
    await Valkey.open(
      environment.get<String>('VALKEY_URL'),
      certificateAuthority: environment.get<String?>('VALKEY_CA_CERT'),
      sharedBy: opening.isolates,
    );
    RateLimiter.open();
    CacheCapability.open(prefix: Valkey.client.url.prefix);
    return true;
  }

  @override
  void start() {}

  @override
  Future<void> close() => Valkey.close();
}
