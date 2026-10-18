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

import 'dart:convert';
import 'dart:io';

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../messages/smtp/support/mail_environment.dart';
import '../../support/auth_harness.dart';

Future<Map<String, Object?>> _receivedBy(String address) async {
  final client = HttpClient();
  try {
    Future<Object?> get(String path, [Map<String, String>? query]) async {
      final response = await (await client.getUrl(
        mailpitApi().replace(path: path, queryParameters: query),
      )).close();
      return jsonDecode(await response.transform(utf8.decoder).join());
    }

    for (var attempt = 0; attempt < 20; attempt++) {
      final found =
          (await get('/api/v1/search', {'query': 'to:"$address"'}))!
              as Map<String, Object?>;
      final messages = found['messages'] as List<Object?>? ?? const [];
      if (messages.isNotEmpty) {
        final id = (messages.first! as Map<String, Object?>)['ID'];
        return (await get('/api/v1/message/$id'))! as Map<String, Object?>;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('Mailpit received no message for $address');
  } finally {
    client.close(force: true);
  }
}

void main() {
  final reworded = SmtpClientBuilder<AuthMail>('reworded-verification')
    ..subject((mail) => 'Confirme ton adresse')
    ..text((mail) => 'Ouvre ${mail.link} (${mail.role})');
  final user = testRole('user');
  final staff = AuthClientBuilder('staff')..emails(emailVerification: reworded);

  setUp(() => openAuth([user, staff]));
  tearDown(closeAuth);

  test('sends the link of a role with the template the role gives', () async {
    final outbox = SmtpCapability.fake();
    final email = freshEmail();
    await asRequest(
      () => staff.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final sent = outbox.sent(reworded).single;
    expect(sent.to, MailAddress(email));
    expect(sent.data.purpose, TokenPurpose.emailVerification);
    expect(sent.data.role, 'staff');
    expect(
      '${sent.data.link}',
      'https://app.example.com/verify-email#token=${sent.data.secret}',
    );
    expect(sent.email.subject, 'Confirme ton adresse');
    expect(await AuthCapability.verifyEmail(sent.data.secret), isTrue);
  });

  test('puts no secret in the path of a link, only in its fragment', () async {
    final email = freshEmail();
    await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final link = sentMails().single.link!;
    expect((link.path, link.query), ('/verify-email', ''));
    expect(link.fragment, startsWith('token='));
  });

  test(
    "delivers scribe's emails through the queue of the mail to the server",
    () async {
      CacheStore.use(MemoryCacheStore());
      addTearDown(() => CacheStore.use(null));
      SmtpCapability.reset();
      SmtpCapability.openWith(
        SmtpMailer(
          MailUrl.parse(smtpTestUrl()),
          timeout: const Duration(seconds: 5),
          onBadCertificate: (certificate) =>
              certificate.subject.contains('Mailpit'),
        ),
        from: MailAddress('accounts@example.com'),
      );
      await QueueCapability.openWith(
        MemoryBroker(),
        queues: [SmtpCapability.queue],
        prefix: 'auth-${Identifier.next()}:',
      );
      addTearDown(QueueCapability.reset);
      final email = freshEmail();
      final tokens =
          (await asRequest(
                    () => user.signUp.password(
                      email: email,
                      password: 'a good password',
                      device: freshDevice(),
                    ),
                  )
                  as SignedIn)
              .session;
      expect(await QueueCapability.drain(), 1);
      final received = await _receivedBy(email);
      expect(received['Subject'], 'Confirm your email');
      expect(
        received['Text'],
        contains('https://app.example.com/verify-email#token='),
      );
      expect(
        await accountTable.find(tokens.accountId),
        isA<Account>().having((a) => a.emailVerifiedAt, 'verified', isNull),
      );
    },
  );
}
