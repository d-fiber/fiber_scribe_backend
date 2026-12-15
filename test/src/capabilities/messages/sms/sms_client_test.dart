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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';

final class _Account {
  const _Account(this.name, this.phone);

  final String name;
  final String phone;
}

final class _Sender implements SmsSender {
  final List<SmsMessage> sent = [];

  @override
  Future<void> send(SmsMessage message) async => sent.add(message);

  @override
  void close() {}
}

const _ada = _Account('Ada', '+33 6 12 34 56 78');

SmsClient<_Account> _loginAlert() => SmsClientBuilder<_Account>('login-alert')
  ..to((account) => account.phone)
  ..text((account) => 'New sign-in on the account of ${account.name}.');

void main() {
  setUp(() => CacheStore.use(MemoryCacheStore()));
  tearDown(() => CacheStore.use(null));
  tearDown(SmsCapability.reset);

  test(
    'catches a message with its template, its data and its number',
    () async {
      final outbox = SmsCapability.fake();
      final template = _loginAlert();

      await template.send(_ada);

      final sent = outbox.sent(template).single;
      expect(sent.data, same(_ada));
      expect(sent.to, '+33612345678');
      expect(sent.text, 'New sign-in on the account of Ada.');
      expect(sent.message.template, 'login-alert');
      expect(outbox.sent(_loginAlert()), isEmpty, reason: 'another template');
    },
  );

  test('lists the codes of auth beside the messages of a template', () async {
    final outbox = SmsCapability.fake();
    await _loginAlert().send(_ada);
    await SmsCapability.send(to: '+33698765432', text: 'Your code 482913');

    expect(outbox.messages.map((m) => (m.to, m.template)), [
      ('+33612345678', 'login-alert'),
      ('+33698765432', null),
    ]);
  });

  test('refuses a template without a number or a text', () async {
    SmsCapability.fake();
    final withoutNumber = SmsClientBuilder<_Account>('no-number')..text((account) => 'Hello');
    final withoutText = SmsClientBuilder<_Account>('no-text')..to((account) => account.phone);

    await expectLater(
      withoutNumber.send(_ada),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('..to('),
        ),
      ),
    );
    await expectLater(
      withoutText.send(_ada),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('..text('),
        ),
      ),
    );
  });

  test('refuses a national number, an empty text and a long one', () async {
    final outbox = SmsCapability.fake();
    for (final (phone, text) in [
      ('06 12 34 56 78', 'Hello'),
      ('+33612345678', ''),
      ('+33612345678', 'x' * 641),
    ]) {
      final template = SmsClientBuilder<_Account>('refused')
        ..to((account) => phone)
        ..text((account) => text);
      await expectLater(
        template.send(_ada),
        throwsArgumentError,
        reason: '$phone, ${text.length} characters',
      );
    }
    expect(outbox.isEmpty, isTrue);
  });

  test('never puts a refused number whole in its error', () async {
    SmsCapability.fake();
    final template = SmsClientBuilder<_Account>('national')
      ..to((account) => '0612345678')
      ..text((account) => 'Hello');

    await expectLater(
      template.send(_ada),
      throwsA(
        isA<ArgumentError>().having(
          (e) => '$e',
          'text',
          isNot(contains('612345678')),
        ),
      ),
    );
  });

  test('refuses a setting given twice, or once it has sent', () async {
    SmsCapability.fake();
    final template = SmsClientBuilder<_Account>('twice')
      ..to((account) => account.phone)
      ..text((account) => 'Hello');

    expect(
      () => template.text((account) => 'Again'),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    await template.send(_ada);
    expect(() => template.to((account) => '+33698765432'), throwsStateError);
  });

  test('refuses a name that is not lowercase letters, digits or dashes', () {
    for (final name in ['ab', 'Login', 'login_alert', '1st', 'a' * 64]) {
      expect(
        () => SmsClientBuilder<_Account>(name),
        throwsArgumentError,
        reason: name,
      );
    }
  });

  test('refuses to send while SMS_URL is not set', () async {
    await expectLater(
      _loginAlert().send(_ada),
      throwsA(isA<BindingError>()),
    );
  });

  group('through the queue', () {
    late MemoryBroker broker;

    setUp(() async {
      Logger.configure(sink: LogRecorder().call);
      await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
      await Valkey.client.command(['DEL', 'q:delayed']);
      broker = MemoryBroker();
      await QueueCapability.openWith(broker, queues: [SmsCapability.queue]);
    });
    tearDown(() async {
      await QueueCapability.reset();
      await Valkey.client.command(['DEL', 'q:delayed']);
      await Valkey.close();
      Logger.reset();
    });

    test(
      'delivers the message with its template, logged without its text',
      () async {
        final lines = <String>[];
        Logger.configure(sink: lines.add);
        final sender = _Sender();
        SmsCapability.openWith(sender);

        await _loginAlert().send(_ada);
        expect(await QueueCapability.drain(), 1);

        final message = sender.sent.single;
        expect((message.to, message.template), ('+33612345678', 'login-alert'));
        final log = lines.join('\n');
        expect(log, contains('login-alert'));
        expect(log, isNot(contains('New sign-in')));
        expect(log, isNot(contains('612345678')));
      },
    );
  });
}
