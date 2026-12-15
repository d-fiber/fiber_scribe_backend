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

import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/src/types/errors/programming_error.dart';
import 'package:test/test.dart';

Matcher _refusedNaming(String text) => throwsA(
  isA<ConfigurationError>().having(
    (error) => error.message,
    'message',
    allOf(contains('VALKEY_URL'), contains(text), isNot(contains('secret'))),
  ),
);

void main() {
  group('ValkeyUrl.trusts', () {
    final named = ValkeyUrl.parse(
      'valkeys+cluster://:secret@node-1.cache.example.com:6379,203.0.113.4:6379',
    );

    for (final (host, trusted) in [
      ('node-1.cache.example.com', true),
      ('NODE-7.Cache.Example.com', true),
      ('replica.node-9.cache.example.com', true),
      ('10.0.0.7', true),
      ('192.168.1.2', true),
      ('127.0.0.1', true),
      ('valkey', true),
      ('203.0.113.9', true),
      ('cache.example.com', false),
      ('node-1.cache.example.com.attacker.test', false),
      ('attacker.test', false),
      ('203.0.114.4', false),
      ('198.51.100.4', false),
      ('2001:db8::1', false),
      ('134744072', false),
      ('0x08080808', false),
    ]) {
      test('${trusted ? 'follows' : 'refuses'} $host', () {
        expect(named.trusts((host: host, port: 6379)), trusted);
      });
    }

    test('takes no top-level domain for the domain of a name', () {
      final url = ValkeyUrl.parse('valkeys+cluster://:secret@cache.com:6379');

      expect(url.trusts((host: 'attacker.com', port: 6379)), isFalse);
    });

    test('takes the /64 of an IPv6 address the address lists', () {
      final url = ValkeyUrl.parse('valkeys+cluster://:secret@[2001:db8::1]');

      expect(url.trusts((host: '2001:db8::ff', port: 6379)), isTrue);
      expect(url.trusts((host: '2001:db8:0:1::1', port: 6379)), isFalse);
    });
  });

  group('ValkeyUrl.parse prefix', () {
    test('reads the prefix, empty when absent, and keeps it on each derived '
        'address', () {
      final url = ValkeyUrl.parse(
        'valkey+sentinel://s1:26379,s2:26379?master=main&prefix=staging-',
      );

      expect(ValkeyUrl.parse('valkey://valkey:6379').prefix, isEmpty);
      expect(url.prefix, 'staging-');
      expect(url.at((host: '10.0.0.7', port: 6379)).prefix, 'staging-');
      expect(url.dedicated(const Duration(seconds: 5)).prefix, 'staging-');
    });

    test('refuses a prefix that is not 16 lowercase letters, digits or '
        'dashes at most', () {
      for (final prefix in ['Upper', 'a_b', 'a' * 17]) {
        expect(
          () => ValkeyUrl.parse('valkey://:secret@valkey:6379?prefix=$prefix'),
          _refusedNaming('prefix'),
          reason: prefix,
        );
      }
    });

    test('speaks every scheme of Valkey and no other', () {
      expect(
        [
          'valkey',
          'rediss',
          'valkey+sentinel',
          'valkeys+cluster',
        ].every(ValkeyUrl.speaks),
        isTrue,
      );
      expect(ValkeyUrl.speaks('sqs'), isFalse);
    });
  });

  group('ValkeyUrl.parse sharedBy', () {
    test('keeps the whole pool for one isolate', () {
      expect(ValkeyUrl.parse('valkey://valkey?pool=8').pool, 8);
    });

    test('divides the pool among isolates, rounding up', () {
      expect(ValkeyUrl.parse('valkey://valkey?pool=8', sharedBy: 3).pool, 3);
      expect(ValkeyUrl.parse('valkey://valkey?pool=8', sharedBy: 4).pool, 2);
    });

    test('keeps at least one connection per isolate', () {
      expect(ValkeyUrl.parse('valkey://valkey', sharedBy: 16).pool, 1);
    });
  });

  group('ValkeyUrl.parse +sentinel', () {
    test('reads the Sentinels, the master and each credential', () {
      final url = ValkeyUrl.parse(
        'valkey+sentinel://:secret@s1,s2:26380,10.0.0.3/2'
        '?master=main&sentinel_user=watcher&sentinel_password=watch',
      );

      expect(url.topology, ValkeyTopology.sentinel);
      expect(url.nodes, [
        (host: 's1', port: 26379),
        (host: 's2', port: 26380),
        (host: '10.0.0.3', port: 26379),
      ]);
      expect(url.master, 'main');
      expect(url.database, 2);
      expect(url.password, 'secret');
      expect(url.sentinelUsername, 'watcher');
      expect(url.sentinelPassword, 'watch');
      expect(url.secure, isFalse);
    });

    test('opens TLS for valkeys+sentinel and rediss+sentinel', () {
      for (final scheme in ['valkeys+sentinel', 'rediss+sentinel']) {
        expect(
          ValkeyUrl.parse('$scheme://:secret@a.example.com?master=m').secure,
          isTrue,
          reason: scheme,
        );
      }
    });

    test('requires the name of the master', () {
      expect(
        () => ValkeyUrl.parse('valkey+sentinel://s1,s2'),
        _refusedNaming('master'),
      );
    });

    test('refuses a password in clear text when a Sentinel is outside', () {
      expect(
        () => ValkeyUrl.parse(
          'valkey+sentinel://s1,sentinel.example.com?master=m'
          '&sentinel_password=secret',
        ),
        _refusedNaming('valkeys://'),
      );
    });

    test('derives the address of the master and of each Sentinel', () {
      final url = ValkeyUrl.parse(
        'valkey+sentinel://:secret@s1/3?master=main&sentinel_password=watch',
      );

      final master = url.at((host: '10.0.0.9', port: 6380));
      final sentinel = url.sentinelAt(url.nodes.first);

      expect(master.topology, ValkeyTopology.server);
      expect(
        (master.host, master.port, master.database),
        ('10.0.0.9', 6380, 3),
      );
      expect(master.password, 'secret');
      expect((sentinel.password, sentinel.database), ('watch', 0));
    });

    test('marks a master outside the network as exposing the password', () {
      final url = ValkeyUrl.parse('valkey+sentinel://:secret@s1?master=m');

      expect(url.at((host: '10.0.0.9', port: 6379)).exposesPassword, isFalse);
      expect(url.at((host: '203.0.113.7', port: 6379)).exposesPassword, isTrue);
    });
  });

  test(
    'ValkeyUrl.parse refuses a password in clear text to a numeric label',
    () {
      for (final host in ['134744072', '0x08080808', '0X8080808']) {
        expect(
          () => ValkeyUrl.parse('valkey://:secret@$host:6379'),
          _refusedNaming('valkeys://'),
          reason: host,
        );
      }
      expect(ValkeyUrl.parse('valkey://:secret@valkey:6379').host, 'valkey');
    },
  );

  test('ValkeyUrl.parse refuses several hosts on a single server', () {
    expect(
      () => ValkeyUrl.parse('valkey://a,b'),
      _refusedNaming('+sentinel or +cluster'),
    );
  });
}
