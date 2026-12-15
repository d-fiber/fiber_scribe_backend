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
import 'dart:math';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/http/auth/account_authentication.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_services/backend.dart' show Valkey;

import '../../support/serving.dart';

final class _Me extends Get<void> {
  @override
  AllowedCaller get caller => AllowedCaller.authenticated;

  @override
  RateLimit? get rateLimit => null;

  @override
  Future<Result> call(RequestContext<void> context) async => Ok('${context.caller.account?.id}');
}

Response _describe(RequestContext context) => Response(
  body: switch (RequestScope.current?.caller) {
    AuthenticatedCaller(:final id, :final role) => '$role $id',
    _ => 'anonymous',
  },
);

void main() {
  final user = AuthClientBuilder('user');
  final random = Random();
  final pipeline = const Pipeline().addMiddleware(requestScope()).addMiddleware(accountAuthentication());

  setUp(() async {
    await TestDatabase.open();
    await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
    RateLimiter.open();
    SmtpCapability.fake();
    AuthCapability.open(
      AuthSettings(
        sessionSecret: 'a-session-secret-of-at-least-32-characters',
        tokenSecret: 'a-token-secret-of-at-least-32-characters!!',
        appUrl: Uri.parse('https://app.example.com'),
      ),
      roles: [user],
      hasher: PasswordHasher(memoryKib: 256, iterations: 1),
    );
    await DatabaseCapability.migrate();
  });

  tearDown(() async {
    AuthCapability.reset();
    SmtpCapability.reset();
    RateLimiter.port = null;
    RateLimiter.peekPort = null;
    RateLimiter.refundPort = null;
    await Valkey.close();
    await TestDatabase.close();
    Migrations.reset();
  });

  Future<SessionTokens> signedUp() async {
    final id = Identifier.next().substring(24);
    final result = await RequestScope.run(
      RequestScope(
        requestId: Identifier.next(),
        ip: '10.${random.nextInt(256)}.${random.nextInt(256)}.${random.nextInt(256)}',
      ),
      () => user.signUp.password(
        email: 'person-$id@example.com',
        password: 'a good password',
        device: DeviceProof('device-$id'),
      ),
    );
    return (result as SignedIn).session;
  }

  test('records the caller of a valid access token', () async {
    final tokens = await signedUp();

    final reply = await send(
      pipeline.addHandler(_describe),
      'GET',
      '/',
      headers: {'authorization': 'Bearer ${tokens.accessToken}'},
    );

    expect(reply.body, 'user ${tokens.accountId}');
  });

  test('lets a request without a bearer token through, anonymous', () async {
    for (final headers in [
      const <String, String>{},
      const {'authorization': 'Basic YWRhOnNlY3JldA=='},
    ]) {
      final reply = await send(pipeline.addHandler(_describe), 'GET', '/', headers: headers);

      expect(reply.status, 200, reason: '$headers');
      expect(reply.body, 'anonymous', reason: '$headers');
    }
  });

  test('answers 401 to a token it does not accept', () async {
    final tokens = await signedUp();
    await AuthCapability.signOut(tokens.sessionId);

    for (final token in ['garbage', tokens.accessToken]) {
      final reply = await send(
        pipeline.addHandler(_describe),
        'GET',
        '/',
        headers: {'authorization': 'Bearer $token'},
      );

      expect(reply.status, 401, reason: token);
    }
  });

  test('opens a route for accounts to the bearer of a session only', () async {
    final tokens = await signedUp();
    final handler = pipeline.addHandler(Endpoints([_Me()]).call);

    final anonymous = await send(handler, 'GET', '/');
    final reply = await send(handler, 'GET', '/', headers: {'authorization': 'Bearer ${tokens.accessToken}'});

    expect(anonymous.status, 401);
    expect(reply.status, 200);
    expect(reply.body, tokens.accountId);
  });
}
