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

import 'dart:io';
import 'dart:typed_data';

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
  /// a link-local address, `%eth0`, is dropped.
  ///
  /// ```dart
  /// RateBucket.address('203.0.113.7'); // 'ip:203.0.113.7'
  /// RateBucket.address('2001:db8:aa:bb:1::7'); // 'ip:2001:db8:aa:bb::/64'
  /// RateBucket.address('::ffff:203.0.113.7'); // 'ip:203.0.113.7'
  /// RateBucket.address(null); // 'ip:unknown'
  /// ```
  static String address(String? ip) {
    if (ip == null) return 'ip:unknown';
    if (_isPlainIPv4(ip)) return 'ip:$ip';
    final parsed = InternetAddress.tryParse(_unzoned(ip));
    if (parsed == null) return 'ip:unknown';
    if (parsed.type == InternetAddressType.IPv4) return 'ip:${parsed.address}';
    final bytes = parsed.rawAddress;
    if (_mapsIPv4(bytes)) return 'ip:${bytes.skip(12).join('.')}';
    final groups = [
      for (var index = 0; index < 8; index += 2)
        ((bytes[index] << 8) | bytes[index + 1]).toRadixString(16),
    ];
    return 'ip:${groups.join(':')}::/64';
  }

  /// Whether [ip] is an IPv4 address written the one way the parser
  /// writes it back: four numbers from 0 to 255, without a leading zero,
  /// joined by dots.
  ///
  /// It is the address of almost every request, and reading it here takes
  /// about 60 ns where `InternetAddress.tryParse` takes about 270, a few
  /// percent of a whole request (measured on 2026-10-09). Any other
  /// spelling goes to the parser, so the bucket of an address does not
  /// depend on the path it took.
  ///
  /// ```dart
  /// _isPlainIPv4('203.0.113.7'); // true
  /// _isPlainIPv4('203.0.113.07'); // false, read by the parser
  /// ```
  static bool _isPlainIPv4(String ip) {
    if (ip.length < 7 || ip.length > 15) return false;
    var parts = 0;
    var value = 0;
    var digits = 0;
    for (var index = 0; index <= ip.length; index++) {
      final unit = index == ip.length ? 0x2e : ip.codeUnitAt(index);
      if (unit == 0x2e) {
        if (digits == 0 || value > 255) return false;
        if (digits > 1 && ip.codeUnitAt(index - digits) == 0x30) return false;
        parts++;
        value = 0;
        digits = 0;
      } else if (unit >= 0x30 && unit <= 0x39) {
        value = value * 10 + unit - 0x30;
        digits++;
        if (digits > 3) return false;
      } else {
        return false;
      }
    }
    return parts == 4;
  }

  /// [ip] without the zone a link-local address may carry, as in `fe80::1%eth0`.
  static String _unzoned(String ip) {
    final zone = ip.indexOf('%');
    return zone < 0 ? ip : ip.substring(0, zone);
  }

  /// Whether [bytes] is an IPv4 address written as IPv6, `::ffff:a.b.c.d`.
  static bool _mapsIPv4(Uint8List bytes) {
    for (var index = 0; index < 10; index++) {
      if (bytes[index] != 0) return false;
    }
    return bytes[10] == 0xff && bytes[11] == 0xff;
  }
}
