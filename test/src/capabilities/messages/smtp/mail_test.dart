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
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import 'support/delivery_harness.dart';
import 'support/mail_environment.dart';

final String _keys = 'k1:${base64.encode(List.filled(32, 7))}';

String _altered(String body) {
  final envelope = jsonDecode(body) as Map<String, Object?>;
  final data = envelope['data']! as Map<String, Object?>;
  final sealed = data['sealed']! as String;
  final at = sealed.indexOf('.') + 10;
  data['sealed'] = sealed.replaceRange(
    at,
    at + 1,
    sealed[at] == 'A' ? 'B' : 'A',
  );
  return jsonEncode(envelope);
}

void main() {
  late MemoryBroker broker;

  setUp(() async {
    Logger.configure(sink: LogRecorder().call);
    await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
    CacheCapability.open();
    await Valkey.client.command(['DEL', 'q:delayed']);
    broker = MemoryBroker();
    await QueueCapability.openWith(broker, queues: [SmtpCapability.queue]);
  });
  tearDown(() async {
    Environment.current = Environment(const {});
    CacheStore.use(null);
    SmtpCapability.reset();
    await QueueCapability.reset();
    await Valkey.client.command(['DEL', 'q:delayed']);
    await Valkey.close();
    Logger.reset();
  });

  final hello = SmtpClientBuilder<String>('hello')
    ..subject((name) => 'Hello')
    ..text((name) => 'Hi $name');
  final ada = MailAddress('ada@example.com');

  test('waits in the queue, then goes out with the default sender', () async {
    final mailer = MemoryMailer();
    SmtpCapability.openWith(
      mailer,
      from: MailAddress('no-reply@fiber.dev', name: 'Fiber'),
    );
    await hello.send('Ada', to: ada);
    expect(mailer.sent, isEmpty);
    expect(await QueueCapability.drain(), 1);
    expect(
      mailer.sent.single.from,
      MailAddress('no-reply@fiber.dev', name: 'Fiber'),
    );
    expect(mailer.sent.single.subject, 'Hello');
  });

  test('does not try again an email refused for good', () async {
    final mailer = FailingMailer(const MailRefused('550 no such user'));
    SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));
    await hello.send('Ada', to: ada);
    await QueueCapability.drain();
    expect(mailer.attempts, 1);
    expect(broker.bodies('mail'), isEmpty);
    expect(broker.bodies('mail-dead'), isEmpty);
    expect(await Valkey.client.command(['ZCARD', 'q:delayed']), 0);
  });

  test('tries again an email the service could not take', () async {
    final mailer = FailingMailer(const MailUnavailable('421 try later'));
    SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));
    await hello.send('Ada', to: ada);
    await QueueCapability.drain();
    expect(mailer.attempts, 1);
    expect(await Valkey.client.command(['ZCARD', 'q:delayed']), greaterThan(0));
  });

  test('puts no word, address or file of an email in the broker', () async {
    SmtpCapability.openWith(
      MemoryMailer(),
      from: MailAddress('no-reply@fiber.dev'),
    );
    final coded = SmtpClientBuilder<String>('coded')
      ..subject((code) => 'Your code $code')
      ..text((code) => 'Type $code to sign in.')
      ..html((code) => '<b>$code</b>')
      ..attach(
        (code) => MailAttachment(
          utf8.encode('receipt $code'),
          filename: 'receipt-$code.txt',
          contentType: 'text/plain',
        ),
      );
    await coded.send('482913', to: ada);

    final body = broker.bodies('mail').single;
    for (final clear in [
      '482913',
      base64.encode(utf8.encode('receipt 482913')),
      'ada@example.com',
      'Your code',
      'coded',
    ]) {
      expect(body, isNot(contains(clear)), reason: clear);
    }
    expect(body, contains('"sealed"'));
  });

  test('buries an email altered in the broker without sending it', () async {
    final mailer = MemoryMailer();
    SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));
    await hello.send('Ada', to: ada);
    final altered = _altered(broker.bodies('mail').single);
    await QueueCapability.reset();
    broker = MemoryBroker();
    await QueueCapability.openWith(broker, queues: [SmtpCapability.queue]);

    await broker.publish('mail', altered);
    await QueueCapability.drain();

    expect(mailer.sent, isEmpty);
    expect(broker.bodies('mail'), isEmpty);
    expect(broker.bodies('mail-dead'), [altered]);
  });

  test('seals with the keys of DATABASE_ENCRYPTION_KEYS once open', () async {
    Environment.current = Environment({'DATABASE_ENCRYPTION_KEYS': _keys});
    SmtpCapability.open(
      'smtp://127.0.0.1:1025?tls=none',
      from: 'no-reply@fiber.dev',
    );
    await hello.send('Ada', to: ada);

    final data =
        (jsonDecode(broker.bodies('mail').single)
                as Map<String, Object?>)['data']!
            as Map<String, Object?>;
    expect(data['sealed'], startsWith('k1.'));
  });

  test('refuses to open without DATABASE_ENCRYPTION_KEYS', () {
    expect(
      () => SmtpCapability.open(
        'smtp://127.0.0.1:1025?tls=none',
        from: 'no-reply@fiber.dev',
      ),
      throwsA(
        isA<ConfigurationError>().having(
          (error) => error.message,
          'message',
          contains('DATABASE_ENCRYPTION_KEYS is required'),
        ),
      ),
    );
  });

  test('delivers a sealed email through the queue to the server', () async {
    final subject = 'Sealed ${Identifier.next()}';
    final sealedHello = SmtpClientBuilder<String>('sealed-hello')
      ..subject((name) => subject)
      ..text((name) => 'Hi $name');
    SmtpCapability.openWith(
      SmtpMailer(
        MailUrl.parse(smtpTestUrl()),
        timeout: const Duration(seconds: 5),
        onBadCertificate: (certificate) =>
            certificate.subject.contains('Mailpit'),
      ),
      from: MailAddress('no-reply@fiber.dev'),
      seal: JobSeal.parse(_keys),
    );
    await sealedHello.send('Ada', to: ada);

    expect(await QueueCapability.drain(), 1);
    final received = await receivedWithSubject(subject);
    expect(received['Text'], contains('Hi Ada'));
  });

  test('refuses a default sender that is not an address', () {
    expect(
      () =>
          SmtpCapability.open('smtp://127.0.0.1:1025?tls=none', from: 'nobody'),
      throwsA(isA<ConfigurationError>()),
    );
  });
}
