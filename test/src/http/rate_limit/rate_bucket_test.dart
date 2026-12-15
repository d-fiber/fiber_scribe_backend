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

import 'package:fiber_scribe_backend/http.dart';
import 'package:test/test.dart';

void main() {
  test('RateBucket.account names the bucket of an account', () {
    expect(RateBucket.account('ana'), 'account:ana');
  });

  group('RateBucket.address', () {
    test('names an IPv4 address as it is', () {
      expect(RateBucket.address('203.0.113.7'), 'ip:203.0.113.7');
    });

    test('names an IPv4 address of four plain parts as it is', () {
      final buckets = [
        for (final ip in ['0.0.0.0', '255.255.255.255', '10.0.0.1']) RateBucket.address(ip),
      ];

      expect(buckets, ['ip:0.0.0.0', 'ip:255.255.255.255', 'ip:10.0.0.1']);
    });

    test('refuses an IPv4 part with a leading zero, read as octal by some systems', () {
      final buckets = [
        for (final ip in ['01.2.3.4', '1.2.3.04', '1.2.3.00', '::ffff:01.2.3.4']) RateBucket.address(ip),
      ];

      expect(buckets, everyElement('ip:unknown'));
    });

    test('refuses an IPv4 address that is malformed', () {
      final buckets = [
        for (final ip in [
          '1.2.3.256',
          '1.2.3',
          '1.2.3.4.5',
          '1..3.4',
          '1.2.3.4.',
          ' 1.2.3.4',
          '1.2.3.4 ',
          '1234.1.1.1',
          '1.2.3.-4',
        ])
          RateBucket.address(ip),
      ];

      expect(buckets, everyElement('ip:unknown'));
    });

    test('counts every address of one IPv6 /64 in one bucket', () {
      expect(
        RateBucket.address('2001:db8:aa:bb:1:2:3:4'),
        'ip:2001:db8:aa:bb::/64',
      );
      expect(
        RateBucket.address('2001:db8:aa:bb:ffff:ffff:ffff:ffff'),
        RateBucket.address('2001:db8:aa:bb::1'),
      );
      expect(
        RateBucket.address('2001:db8:aa:bc::1'),
        isNot(RateBucket.address('2001:db8:aa:bb::1')),
      );
    });

    test('writes one IPv6 prefix one way whatever its spelling', () {
      expect(
        RateBucket.address('2001:0DB8:0000:0001::9'),
        RateBucket.address('2001:db8:0:1:0:0:0:1'),
      );
    });

    test('counts an IPv4-mapped IPv6 address as its IPv4 address', () {
      expect(RateBucket.address('::ffff:203.0.113.7'), 'ip:203.0.113.7');
    });

    test('drops the zone of a link-local address', () {
      expect(RateBucket.address('fe80::1%eth0'), 'ip:fe80:0:0:0::/64');
    });

    test('puts an absent or unreadable address in the unknown bucket', () {
      expect(RateBucket.address(null), 'ip:unknown');
      expect(RateBucket.address(''), 'ip:unknown');
      expect(RateBucket.address('not an address'), 'ip:unknown');
      expect(RateBucket.address('x' * 5000), 'ip:unknown');
    });
  });
}
