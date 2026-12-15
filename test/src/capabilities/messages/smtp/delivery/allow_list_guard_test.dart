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
import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/delivery_harness.dart';

void main() {
  final h = useDeliveryHarness();

  test(
    'holds back the recipients outside MAIL_ALLOW, never their address',
    () async {
      final mailer = MemoryMailer();
      final recorder = LogRecorder();
      Logger.configure(sink: recorder.call);
      SmtpCapability.openWith(
        mailer,
        from: h.sender,
        allow: AllowedDomains(const ['example.com']),
      );
      await SmtpCapability.deliver(
        h.hello.render('Ada', to: MailAddress('ada@gmail.com')),
      );
      await SmtpCapability.deliver(h.hello.render('Ada', to: h.ada));
      expect(mailer.sent.single.to.single, h.ada);
      expect(
        recorder.entries.map((e) => e['message']),
        contains('recipients held back, outside MAIL_ALLOW'),
      );
      expect('${recorder.entries}', isNot(contains('gmail')));
    },
  );

  test('holds back a copy or a blind copy outside MAIL_ALLOW too', () async {
    final mailer = MemoryMailer();
    SmtpCapability.openWith(
      mailer,
      from: h.sender,
      allow: AllowedDomains(const ['example.com']),
    );
    final grace = MailAddress('grace@example.com');

    await SmtpCapability.deliver(
      h.hello.render(
        'Ada',
        to: h.ada,
        cc: [MailAddress('eve@gmail.com'), grace],
        bcc: [MailAddress('mallory@gmail.com')],
      ),
    );

    final sent = mailer.sent.single;
    expect(sent.to, [h.ada]);
    expect(sent.cc, [grace]);
    expect(sent.bcc, isEmpty);
  });
}
