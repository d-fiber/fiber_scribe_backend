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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/delivery_harness.dart';
import '../support/fake_smtp_server.dart';

void main() {
  final h = useDeliveryHarness();

  test('holds back an address refused for good, until it is lifted', () async {
    final suppressions = MemorySuppressionList();
    final eve = MailAddress('eve@example.com');
    SmtpCapability.openWith(
      FailingMailer(MailRefused('550 [redacted] unknown', recipients: [eve])),
      from: h.sender,
      suppressions: suppressions,
    );
    await SmtpCapability.deliver(h.hello.render('Eve', to: eve));
    expect(suppressions.reasons.values, ['550 [redacted] unknown']);
    final mailer = MemoryMailer();
    SmtpCapability.openWith(
      mailer,
      from: h.sender,
      suppressions: suppressions,
    );
    await SmtpCapability.deliver(h.hello.render('Eve', to: eve));
    expect(mailer.sent, isEmpty);
    await SmtpCapability.unsuppress(eve);
    await SmtpCapability.deliver(h.hello.render('Eve', to: eve));
    expect(mailer.sent, hasLength(1));
  });

  test('holds back no one for a refusal of the message as a whole', () async {
    final suppressions = MemorySuppressionList();
    SmtpCapability.openWith(
      FailingMailer(const MailRefused('554 message rejected')),
      from: h.sender,
      suppressions: suppressions,
    );
    await SmtpCapability.deliver(h.hello.render('Ada', to: h.ada));
    expect(suppressions.reasons, isEmpty);
  });

  group('over SMTP, a recipient refused', () {
    final eve = MailAddress('eve@example.com');
    late FakeSmtpServer server;
    late MemorySuppressionList suppressions;

    Future<void> refuseEve(String reply) async {
      server = await FakeSmtpServer.start(
        answer: (line) => line == 'RCPT TO:<eve@example.com>' ? reply : null,
      );
      addTearDown(server.close);
      suppressions = MemorySuppressionList();
      final mailer = SmtpMailer(MailUrl.parse(server.url));
      addTearDown(mailer.close);
      SmtpCapability.openWith(
        mailer,
        from: h.sender,
        suppressions: suppressions,
      );
    }

    test(
      'as unknown is suppressed, and the others still get the email',
      () async {
        await refuseEve('550 5.1.1 <eve@example.com> unknown\r\n');
        await SmtpCapability.deliver(
          h.hello.render('All', to: eve, cc: [h.ada]),
        );
        expect(
          server.received.where((line) => line.startsWith('RCPT')),
          [
            'RCPT TO:<eve@example.com>',
            'RCPT TO:<ada@example.com>',
            'RCPT TO:<ada@example.com>',
          ],
          reason: 'every recipient is named, then the email goes to the rest',
        );
        expect(server.messages, hasLength(1));
        expect(await suppressions.suppressedAmong([eve, h.ada]), {eve});
      },
    );

    test(
      'by a relay that denies it suppresses no one and is tried again',
      () async {
        await refuseEve('554 5.7.1 Relay access denied\r\n');
        await expectLater(
          SmtpCapability.deliver(h.hello.render('All', to: eve, cc: [h.ada])),
          throwsA(isA<MailUnavailable>()),
        );
        expect(server.messages, isEmpty);
        expect(suppressions.reasons, isEmpty);
      },
    );

    test('without an enhanced code suppresses no one', () async {
      await refuseEve('550 no such user here\r\n');
      await expectLater(
        SmtpCapability.deliver(h.hello.render('Eve', to: eve)),
        throwsA(isA<MailUnavailable>()),
      );
      expect(suppressions.reasons, isEmpty);
    });
  });
}
