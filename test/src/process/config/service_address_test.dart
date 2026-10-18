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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/clients/postgres/connection/database_url.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/process/config/service_address.dart';
import 'package:test/test.dart';
import '../../support/clients.dart';

Matcher _invalidVariable(String variable) => throwsA(
  isA<ConfigurationError>().having(
    (error) => error.message,
    'message',
    contains(variable),
  ),
);

void main() {
  group('ServiceAddress', () {
    test('decodes the user and a password that holds a colon', () {
      final address = ServiceAddress(Uri.parse('smtp://ada:s%40fe:x@mail'));

      expect(address.credentials, (user: 'ada', password: 's@fe:x'));
    });

    test('reads an empty user or no credentials as null', () {
      expect(
        ServiceAddress(Uri.parse('valkey://:secret@cache')).credentials,
        (user: null, password: 'secret'),
      );
      expect(
        ServiceAddress(Uri.parse('valkey://cache')).credentials,
        (user: null, password: null),
      );
    });

    test('reads a bounded parameter, or its fallback when absent', () {
      final address = ServiceAddress(Uri.parse('x://h?pool=8'));

      expect(address.boundedParameter('X_URL', 'pool', 4, min: 1, max: 64), 8);
      expect(address.boundedParameter('X_URL', 'size', 4, min: 1, max: 64), 4);
    });

    test('refuses a parameter outside its bounds, naming the variable', () {
      final address = ServiceAddress(Uri.parse('x://h?pool=0&size=a'));

      expect(
        () => address.boundedParameter('X_URL', 'pool', 4, min: 1, max: 64),
        _invalidVariable('X_URL'),
      );
      expect(
        () => address.boundedParameter('X_URL', 'size', 4, min: 1, max: 64),
        _invalidVariable('X_URL'),
      );
    });

    test('refuses a certificate authority that is not PEM', () {
      expect(
        () => trustingPem('not a certificate', variable: 'VALKEY_CA_CERT'),
        _invalidVariable('VALKEY_CA_CERT'),
      );
    });
  });

  group('the addresses that read through it', () {
    test('Valkey refuses an unknown scheme or a bad pool as configuration', () {
      expect(
        () => ValkeyUrl.parse('http://cache'),
        _invalidVariable('VALKEY_URL'),
      );
      expect(
        () => ValkeyUrl.parse('valkey://cache?pool=0'),
        _invalidVariable('VALKEY_URL'),
      );
    });

    test('Valkey sends a password in clear text only inside the network', () {
      const inside = [
        'valkey://:secret@127.0.0.1:6379',
        'valkey://:secret@[::1]:6379',
        'valkey://:secret@10.0.0.5',
        'valkey://:secret@172.16.0.9',
        'valkey://:secret@172.31.255.1',
        'valkey://:secret@192.168.1.2',
        'valkey://:secret@169.254.10.10',
        'valkey://:secret@[fd12:3456::1]',
        'valkey://:secret@[fe80::1]',
        'valkey://:secret@valkey:6379',
        'redis://:secret@localhost',
        'valkey://cache.example.com',
        'valkeys://:secret@cache.example.com',
        'rediss://:secret@203.0.113.7',
      ];
      for (final address in inside) {
        expect(ValkeyUrl.parse(address).host, isNotEmpty, reason: address);
      }
    });

    test('Valkey refuses a password in clear text to a public host', () {
      const outside = [
        'valkey://:secret@cache.example.com',
        'redis://user:secret@cache.example.com:6379',
        'valkey://:secret@203.0.113.7',
        'valkey://:secret@172.32.0.1',
        'valkey://:secret@[2001:db8::1]',
      ];
      for (final address in outside) {
        expect(
          () => ValkeyUrl.parse(address),
          throwsA(
            isA<ConfigurationError>().having(
              (error) => error.message,
              'message',
              allOf(
                contains('VALKEY_URL'),
                contains('valkeys://'),
                isNot(contains('secret')),
              ),
            ),
          ),
          reason: address,
        );
      }
    });

    test('an unknown scheme is refused without quoting it', () {
      const leaked = 'hunter2';
      final refusals = <String, void Function()>{
        'VALKEY_URL': () => ValkeyUrl.parse('$leaked://cache'),
        'DATABASE_URL': () => DatabaseUrl.parse('$leaked:x@db/main'),
        'BUCKET_URL': () => BucketUrl.parse('$leaked://files'),
        'MAIL_URL': () => MailUrl.parse('$leaked://mail'),
        'QUEUE_URL': () => QueueUrl.parse('$leaked:x@queue'),
      };
      for (final MapEntry(key: variable, value: parse) in refusals.entries) {
        expect(
          parse,
          throwsA(
            isA<ConfigurationError>().having(
              (error) => error.message,
              'message',
              allOf(contains(variable), isNot(contains(leaked))),
            ),
          ),
          reason: variable,
        );
      }
    });

    test('Postgres reads its credentials and bounds its timeouts', () {
      final url = DatabaseUrl.parse(
        'postgres://app:p%3Ass@db/main?query_timeout_ms=2000',
      );

      expect(url.endpoint.username, 'app');
      expect(url.endpoint.password, 'p:ss');
      expect(
        () => DatabaseUrl.parse('postgres://db/main?lock_timeout_ms=1'),
        _invalidVariable('DATABASE_URL'),
      );
    });
  });
}
