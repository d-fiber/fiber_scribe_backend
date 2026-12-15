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

void main() {
  final h = useDeliveryHarness();

  test('sends an email once when the queue delivers it again', () async {
    final mailer = MemoryMailer();
    SmtpCapability.openWith(mailer, from: h.sender);
    final email = h.hello.render('Ada', to: h.ada);
    await SmtpCapability.deliver(email);
    await SmtpCapability.deliver(Email.fromJson(email.toJson()));
    expect(mailer.sent, hasLength(1));
  });

  test(
    'sends an email whose marker cannot be read, and never throws for it',
    () async {
      final mailer = MemoryMailer();
      SmtpCapability.openWith(mailer, from: h.sender);
      final previous = CacheStore.use(BrokenCacheStore());
      addTearDown(() => CacheStore.use(previous));
      final email = h.hello.render('Ada', to: h.ada);
      await SmtpCapability.deliver(email);
      await SmtpCapability.deliver(email);
      expect(mailer.sent, hasLength(2));
    },
  );

  test('marks no email the service refused for good', () async {
    SmtpCapability.openWith(
      FailingMailer(const MailRefused('550 no such user')),
      from: h.sender,
    );
    final email = h.hello.render('Ada', to: h.ada);
    await SmtpCapability.deliver(email);
    expect(await CacheStore.current.get('mail:sent:${email.id}'), isNull);
  });
}
