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

import 'package:engine/kit.dart' as kit;

/// The names of the buckets a limit counts on, built the same way wherever
/// a limit is counted.
abstract final class RateBucket {
  /// The bucket of the account [id], which a caller that proved an account
  /// counts in wherever it calls from.
  ///
  /// ```dart
  /// RateBucket.account('0192f6a4-7c1e-7d2a-9b1e-3f2a1c0d4e5f');
  /// // 'account:0192f6a4-7c1e-7d2a-9b1e-3f2a1c0d4e5f'
  /// ```
  static String account(String id) => 'account:$id';

  /// The bucket of a caller known only by its address [ip].
  ///
  /// An IPv4 address is its own bucket. An IPv6 address counts in the
  /// bucket of its /64 prefix, since a single subscriber is handed a whole
  /// /64 and could otherwise draw a fresh bucket for every call. An
  /// IPv4-mapped IPv6 address counts as the IPv4 address it carries, and an
  /// address that is absent or unreadable lands in `ip:unknown`, so that a
  /// malformed value can neither escape the limit nor grow a key. The zone of
  /// a link-local address, `%eth0`, is dropped. The engine reads the
  /// address, so every language counts it in the same bucket.
  ///
  /// ```dart
  /// RateBucket.address('203.0.113.7'); // 'ip:203.0.113.7'
  /// RateBucket.address('2001:db8:aa:bb:1::7'); // 'ip:2001:db8:aa:bb::/64'
  /// RateBucket.address('::ffff:203.0.113.7'); // 'ip:203.0.113.7'
  /// RateBucket.address(null); // 'ip:unknown'
  /// ```
  static String address(String? ip) => kit.rateAddressBucket(ip);
}
