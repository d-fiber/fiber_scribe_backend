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
import 'package:test/test.dart';

final class _Account {
  const _Account(this.id);

  final String id;
}

void main() {
  tearDown(SmtpCapability.reset);

  final ada = MailAddress('ada@example.com');
  final welcome = SmtpClientBuilder<_Account>('welcome')
    ..subject((account) => 'Welcome')
    ..text((account) => 'Your account ${account.id} is ready.');
  final goodbye = SmtpClientBuilder<String>('goodbye')
    ..subject((name) => 'Goodbye')
    ..text((name) => 'Farewell, $name.');

  test(
    'catches each email with its template, typed data and recipient',
    () async {
      final outbox = SmtpCapability.fake();
      await welcome.send(const _Account('account-1'), to: ada);
      await goodbye.send('Ada', to: ada);
      final sent = outbox.sent(welcome).single;
      expect(sent.data.id, 'account-1');
      expect(sent.to, ada);
      expect(sent.email.text, 'Your account account-1 is ready.');
      expect(outbox.sent(goodbye).single.data, 'Ada');
      expect(outbox.emails, hasLength(2));
    },
  );

  test('starts empty, and is gone once the mail is reset', () async {
    final outbox = SmtpCapability.fake();
    expect(outbox.isEmpty, isTrue);
    await goodbye.send('Ada', to: ada);
    expect(outbox.isEmpty, isFalse);
    SmtpCapability.reset();
    expect(SmtpCapability.fake().isEmpty, isTrue);
  });
}
