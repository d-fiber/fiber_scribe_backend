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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../support/fake_endpoint.dart';

void main() {
  late FixedClock clock;

  setUp(() {
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
  });
  tearDown(Clock.reset);

  test('reads long-lived keys from the environment first', () async {
    final chain = AwsCredentialChain(
      environment: const {
        'AWS_ACCESS_KEY_ID': 'AKID',
        'AWS_SECRET_ACCESS_KEY': 'secret',
        'AWS_CONTAINER_CREDENTIALS_FULL_URI': 'http://127.0.0.1:1/never',
      },
    );
    addTearDown(chain.close);
    final credentials = await chain.current();
    expect(credentials.accessKeyId, 'AKID');
    expect(credentials.expiration, isNull);
  });

  group('the container endpoint', () {
    late FakeEndpoint endpoint;
    var issued = 0;

    setUp(() async {
      issued = 0;
      endpoint = await FakeEndpoint.start((request) async {
        issued++;
        return (
          200,
          {
            'AccessKeyId': 'ASIA$issued',
            'SecretAccessKey': 'secret',
            'Token': 'token',
            'Expiration': clock.now().add(const Duration(hours: 1)).toIso8601String(),
          },
        );
      });
    });
    tearDown(() => endpoint.close());

    AwsCredentialChain chain() => AwsCredentialChain(
      environment: {
        'AWS_CONTAINER_CREDENTIALS_FULL_URI': endpoint.uri('/creds').toString(),
        'AWS_CONTAINER_AUTHORIZATION_TOKEN': 'container-token',
      },
    );

    test('gives temporary credentials, sending the container token', () async {
      final credentials = await chain().current();
      expect(credentials.accessKeyId, 'ASIA1');
      expect(credentials.sessionToken, 'token');
      expect(
        endpoint.requests.single.headers.value('authorization'),
        'container-token',
      );
    });

    test('asks once for callers arriving together', () async {
      final source = chain();
      await Future.wait([source.current(), source.current(), source.current()]);
      expect(issued, 1);
    });

    test(
      'keeps the credentials until five minutes before they expire',
      () async {
        final source = chain();
        await source.current();
        clock.advance(const Duration(minutes: 54));
        expect((await source.current()).accessKeyId, 'ASIA1');
        clock.advance(const Duration(minutes: 2));
        expect((await source.current()).accessKeyId, 'ASIA2');
      },
    );
  });

  test('refuses a relative address that names a host of its own', () async {
    final endpoint = await FakeEndpoint.start(
      (request) async => (200, <String, Object?>{}),
    );
    addTearDown(endpoint.close);
    final authority = endpoint.uri('/').authority;
    for (final relative in ['@$authority/creds', ':1@$authority/creds']) {
      final chain = AwsCredentialChain(
        environment: {
          'AWS_CONTAINER_CREDENTIALS_RELATIVE_URI': relative,
          'AWS_CONTAINER_AUTHORIZATION_TOKEN': 'container-token',
        },
      );
      addTearDown(chain.close);

      await expectLater(
        chain.current(),
        throwsA(isA<ConfigurationError>()),
        reason: relative,
      );
    }
    expect(endpoint.requests, isEmpty);
  });

  test('refuses a full address that would leave the machine in the clear', () {
    final chain = AwsCredentialChain(
      environment: const {
        'AWS_CONTAINER_CREDENTIALS_FULL_URI': 'http://attacker.example/creds',
      },
    );
    expect(chain.current, throwsA(isA<ConfigurationError>()));
  });

  test('names what to set when no source holds credentials', () {
    final chain = AwsCredentialChain(environment: const {});
    expect(chain.current, throwsA(isA<ConfigurationError>()));
  });
}
