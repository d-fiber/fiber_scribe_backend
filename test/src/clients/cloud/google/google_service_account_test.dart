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
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../support/fake_endpoint.dart';

void main() {
  late FixedClock clock;
  late FakeEndpoint metadata;
  var issued = 0;

  setUp(() async {
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
    issued = 0;
    metadata = await FakeEndpoint.start((request) async {
      if (request.headers.value('metadata-flavor') != 'Google') {
        return (403, null);
      }
      if (request.uri.path.endsWith('/email')) {
        return (200, 'runner@project.iam.gserviceaccount.com');
      }
      issued++;
      return (200, {'access_token': 'token-$issued', 'expires_in': 3599});
    });
  });
  tearDown(() async {
    Clock.reset();
    await metadata.close();
  });

  test(
    'fetches the token of the service account from the metadata server',
    () async {
      final account = GoogleServiceAccount(metadataHost: metadata.authority);
      expect(await account.token(), 'token-1');
      expect(
        metadata.requests.single.uri.path,
        '/computeMetadata/v1/instance/service-accounts/default/token',
      );
    },
  );

  test('keeps the token until a minute before it expires', () async {
    final account = GoogleServiceAccount(metadataHost: metadata.authority);
    await account.token();
    clock.advance(const Duration(minutes: 58));
    expect(await account.token(), 'token-1');
    clock.advance(const Duration(minutes: 1));
    expect(await account.token(), 'token-2');
  });

  test('throws when no metadata server answers', () {
    final account = GoogleServiceAccount(metadataHost: '127.0.0.1:1');
    expect(account.token, throwsA(isA<CloudUnavailable>()));
  });

  test('reads the email of the account once, then keeps it', () async {
    final account = GoogleServiceAccount(metadataHost: metadata.authority);
    expect(await account.email(), 'runner@project.iam.gserviceaccount.com');
    await account.email();
    expect(metadata.requests, hasLength(1));
  });
}
