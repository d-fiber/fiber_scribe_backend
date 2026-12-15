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
import 'dart:typed_data';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';
import '../../../../support/clients.dart';

final Uint8List _pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 a receipt'));

final BucketClient _invoice = BucketClientBuilder('invoice')
  ..private('mail-invoices/{orderId}/invoice')
  ..accept(const [FileType.pdf], maxSize: const Size.megabytes(1));

final BucketClient _archive = BucketClientBuilder('archive')
  ..private('mail-archives/{orderId}/archive')
  ..accept(const [FileType.pdf], maxSize: const Size.megabytes(11));

MailAttachment _receiptOf(String order) => MailAttachment(
  _pdf,
  filename: 'receipt-$order.pdf',
  contentType: 'application/pdf',
);

final SmtpClient<String> _receipt = SmtpClientBuilder<String>('receipt')
  ..subject((order) => 'Your receipt')
  ..text((order) => 'Thank you for order $order.')
  ..attach(_receiptOf);

final SmtpClient<String> _invoiced = SmtpClientBuilder<String>('invoiced')
  ..subject((order) => 'Your invoice')
  ..text((order) => 'Your invoice for order $order.')
  ..attach(_receiptOf)
  ..attach(
    (order) => MailAttachment.stored(
      _invoice,
      [order],
      filename: 'invoice-$order.pdf',
    ),
  );

Email _throughQueue(Email email) => Email.fromJson(
  jsonDecode(jsonEncode(email.toJson())) as Map<String, Object?>,
);

void main() {
  final ada = MailAddress('ada@example.com');

  setUp(() async {
    Logger.configure(sink: LogRecorder().call);
    CacheStore.use(MemoryCacheStore());
    await TestDatabase.open();
    await BucketCapability.openWith(MemoryObjectStore());
    await Postgres.migrate();
  });
  tearDown(() async {
    CacheStore.use(null);
    SmtpCapability.reset();
    await BucketCapability.reset();
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  test('carries the bytes of a file through the queue to the mailer', () async {
    final outbox = SmtpCapability.fake();
    await _receipt.send('order-1', to: ada);
    final email = outbox.sent(_receipt).single.email;
    final mailer = MemoryMailer();
    SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));

    await SmtpCapability.deliver(_throughQueue(email));

    final file = mailer.sent.single.attachments.single as BytesAttachment;
    expect(
      (file.filename, file.contentType),
      ('receipt-order-1.pdf', 'application/pdf'),
    );
    expect(file.bytes, _pdf);
  });

  test(
    'carries a stored file by reference, then its bytes when sent',
    () async {
      await _invoice.upload(_pdf, ['order-2'], filename: 'invoice.pdf');
      final outbox = SmtpCapability.fake();
      await _invoiced.send('order-2', to: ada);
      final email = outbox.sent(_invoiced).single.email;
      expect(
        jsonEncode(email.attachments.last.toJson()),
        isNot(contains(base64Encode(_pdf))),
      );
      final mailer = MemoryMailer();
      SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));

      await SmtpCapability.deliver(_throughQueue(email));

      final files = [
        for (final file in mailer.sent.single.attachments) file as BytesAttachment,
      ];
      expect(
        [for (final file in files) (file.filename, file.contentType)],
        [
          ('receipt-order-2.pdf', 'application/pdf'),
          ('invoice-order-2.pdf', 'application/pdf'),
        ],
      );
      expect(files.last.bytes, _pdf);
    },
  );

  test('refuses to send a stored file that was never uploaded', () async {
    SmtpCapability.fake();

    await expectLater(
      _invoiced.send('order-3', to: ada),
      throwsStateError,
    );
  });

  test(
    'sends nothing when the stored file is gone by the time the email leaves',
    () async {
      await _invoice.upload(_pdf, ['order-4'], filename: 'invoice.pdf');
      final outbox = SmtpCapability.fake();
      await _invoiced.send('order-4', to: ada);
      await _invoice.remove(['order-4']);
      final mailer = MemoryMailer();
      SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));

      await SmtpCapability.deliver(_throughQueue(outbox.emails.single));

      expect(mailer.sent, isEmpty);
    },
  );

  test('refuses bytes heavier than a queue message takes', () async {
    final heavy = SmtpClientBuilder<String>('heavy')
      ..subject((order) => 'Your archive')
      ..text((order) => 'Attached.')
      ..attach(
        (order) => MailAttachment(
          Uint8List(MailAttachment.maxBytesInQueue + 1),
          filename: 'archive.pdf',
          contentType: 'application/pdf',
        ),
      );
    SmtpCapability.fake();

    await expectLater(
      heavy.send('order-5', to: ada),
      throwsArgumentError,
    );
  });

  test('refuses stored files heavier than the cap together', () async {
    final archive = Uint8List(MailAttachment.maxTotalBytes + 1)..setRange(0, 5, utf8.encode('%PDF-'));
    await _archive.upload(archive, ['order-6'], filename: 'archive.pdf');
    final archived = SmtpClientBuilder<String>('archived')
      ..subject((order) => 'Your archive')
      ..text((order) => 'Attached.')
      ..attach(
        (order) => MailAttachment.stored(_archive, [order], filename: 'a.pdf'),
      );
    SmtpCapability.fake();

    await expectLater(
      archived.send('order-6', to: ada),
      throwsArgumentError,
    );
  });

  test('refuses a file name a client would read as a path or a header', () {
    for (final name in [
      '',
      '../secret.pdf',
      'a/b.pdf',
      'a\r\nb.pdf',
      'a' * 256,
    ]) {
      expect(
        () => MailAttachment(
          _pdf,
          filename: name,
          contentType: 'application/pdf',
        ),
        throwsArgumentError,
        reason: name,
      );
      expect(
        () => MailAttachment.stored(_invoice, const ['x'], filename: name),
        throwsArgumentError,
        reason: name,
      );
    }
  });

  test('refuses a media type that would break its header', () {
    for (final type in ['', 'pdf', 'application/pdf\r\nBcc: x', 'a/b; c=d']) {
      expect(
        () => MailAttachment(_pdf, filename: 'a.pdf', contentType: type),
        throwsArgumentError,
        reason: type,
      );
    }
  });
}
