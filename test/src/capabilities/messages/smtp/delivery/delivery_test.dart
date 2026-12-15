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
import 'package:fiber_scribe_backend/src/capabilities/messages/smtp/delivery/delivery.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/smtp/delivery/delivery_log.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/smtp/delivery/delivery_outcome.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/delivery_harness.dart';

void main() {
  final h = useDeliveryHarness();

  test(
    'runs its guards in order, each on what the previous let through',
    () async {
      final seen = <String>[];
      final mailer = MemoryMailer();
      final bob = MailAddress('bob@example.com');
      final delivery = Delivery(
        mailer,
        from: h.sender,
        guards: [
          (email) async {
            seen.add('first ${email.to.length}');
            return email.onlyFor({bob});
          },
          (email) async {
            seen.add('second ${email.to.single.email}');
            return email;
          },
        ],
      );
      await delivery.deliver(
        Email(to: [h.ada, bob], subject: 'Hello', text: 'Hi Ada'),
      );
      expect(seen, ['first 2', 'second bob@example.com']);
      expect(mailer.sent.single.to.single, bob);
      expect(mailer.sent.single.from, h.sender);
    },
  );

  test('stops at the first guard that holds the email back', () async {
    final mailer = MemoryMailer();
    var reached = false;
    await Delivery(
      mailer,
      from: h.sender,
      guards: [
        (email) async => null,
        (email) async {
          reached = true;
          return email;
        },
      ],
    ).deliver(h.hello.render('Ada', to: h.ada));
    expect(mailer.sent, isEmpty);
    expect(reached, isFalse);
  });

  test('tells its observers each outcome, in order', () async {
    final heard = <String>[];
    List<DeliveryObserver> observers() => [
      for (final name in ['one', 'two']) (outcome) async => heard.add('$name ${outcome.runtimeType}'),
    ];
    final email = h.hello.render('Ada', to: h.ada);
    await Delivery(
      MemoryMailer(),
      from: h.sender,
      observers: observers(),
    ).deliver(email);
    await Delivery(
      FailingMailer(const MailRefused('550 [redacted] unknown')),
      from: h.sender,
      observers: observers(),
    ).deliver(email);
    await expectLater(
      Delivery(
        FailingMailer(const MailUnavailable('421 later')),
        from: h.sender,
        observers: observers(),
      ).deliver(email),
      throwsA(isA<MailUnavailable>()),
    );
    expect(heard, [
      'one DeliverySent',
      'two DeliverySent',
      'one DeliveryRefused',
      'two DeliveryRefused',
      'one DeliveryFailed',
      'two DeliveryFailed',
    ]);
  });

  test(
    'refuses the whole email once when the message is refused and an address comes twice',
    () async {
      final heard = <DeliveryOutcome>[];
      final mailer = FailingMailer(const MailRefused('554 message refused'));
      await Delivery(
        mailer,
        from: h.sender,
        observers: [(outcome) async => heard.add(outcome)],
      ).deliver(
        Email(to: [h.ada], cc: [h.ada], subject: 'Hello', text: 'Hi Ada'),
      );
      expect(mailer.attempts, 1, reason: 'a refused message is not resent');
      expect(heard, hasLength(1));
      final refused = heard.single as DeliveryRefused;
      expect(refused.email.recipients, [h.ada, h.ada]);
    },
  );

  test(
    'sends again to the others when the refused address also comes twice',
    () async {
      final bob = MailAddress('bob@example.com');
      final heard = <DeliveryOutcome>[];
      final mailer = _RefusingOnce(
        MailRefused('550 5.1.1 [redacted] unknown', recipients: [bob, bob]),
      );
      await Delivery(
        mailer,
        from: h.sender,
        observers: [(outcome) async => heard.add(outcome)],
      ).deliver(
        Email(to: [h.ada, bob], cc: [bob], subject: 'Hello', text: 'Hi'),
      );
      expect(mailer.sent.single.recipients, [h.ada]);
      expect(heard.map((outcome) => outcome.runtimeType), [
        DeliveryRefused,
        DeliverySent,
      ]);
    },
  );

  test('logs a refusal for good by its count, never an address', () async {
    final email = h.hello.render('Ada', to: h.ada);
    await const DeliveryLog().heard(
      DeliveryRefused(email, const MailRefused('550 [redacted] unknown')),
    );
    await const DeliveryLog().heard(DeliverySent(email));
    expect(h.messages, ['email refused for good, not tried again']);
    expect('${h.log.entries}', isNot(contains('ada@')));
  });
}

final class _RefusingOnce implements Mailer {
  _RefusingOnce(this.refusal);

  final MailRefused refusal;

  final List<Email> sent = [];

  var _refused = false;

  @override
  Future<void> send(Email email) async {
    if (!_refused) {
      _refused = true;
      throw refusal;
    }
    sent.add(email);
  }

  @override
  Future<void> close() async {}
}
