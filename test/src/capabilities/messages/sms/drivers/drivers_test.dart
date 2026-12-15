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

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/brevo_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/ovh_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/sns_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/twilio_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/vonage_sender.dart';
import 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_api.dart';
import 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:test/test.dart';

import '../support/fake_provider.dart';

void main() {
  late FakeProvider provider;
  final message = SmsMessage(to: '+33612345678', text: 'Your code is 123456');

  setUp(() async => provider = await FakeProvider.start());
  tearDown(() => provider.close());

  String basic(String user, String secret) => 'Basic ${base64.encode(utf8.encode('$user:$secret'))}';

  group('Twilio', () {
    TwilioSender sender() => TwilioSender(
      account: 'AC1',
      user: 'SK1',
      secret: 'key-secret',
      from: '+15005550006',
      base: provider.uri,
    );

    test('posts the message as a form, signed in with the key', () async {
      provider.answers['/2010-04-01/Accounts/AC1/Messages.json'] = (201, '{}');
      await sender().send(message);
      final request = provider.received.single;
      expect(request.headers['authorization'], basic('SK1', 'key-secret'));
      expect(request.form, {
        'To': '+33612345678',
        'Body': 'Your code is 123456',
        'From': '+15005550006',
      });
    });

    test('tries a 429 again, and refuses a 400 for good', () async {
      const path = '/2010-04-01/Accounts/AC1/Messages.json';
      provider.answers[path] = (429, '{"code":20429}');
      await expectLater(
        sender().send(message),
        throwsA(isA<CloudUnavailable>()),
      );
      provider.answers[path] = (400, '{"code":21211}');
      await expectLater(sender().send(message), throwsA(isA<CloudRefusal>()));
    });
  });

  group('SNS', () {
    test(
      'publishes to the number as a transactional message, signed',
      () async {
        final sender = SnsSender(
          AwsApi(
            region: 'eu-west-3',
            service: 'sns',
            credentials: AwsCredentialChain(
              environment: {
                'AWS_ACCESS_KEY_ID': 'AKIDEXAMPLE',
                'AWS_SECRET_ACCESS_KEY': 'secret',
              },
            ),
          ),
          region: 'eu-west-3',
          senderId: 'Scribe',
          base: provider.uri.replace(path: '/'),
        );
        await sender.send(message);
        final request = provider.received.single;
        expect(
          request.headers['authorization'],
          startsWith('AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/'),
        );
        expect(request.form, {
          'Action': 'Publish',
          'Version': '2010-03-31',
          'PhoneNumber': '+33612345678',
          'Message': 'Your code is 123456',
          'MessageAttributes.entry.1.Name': 'AWS.SNS.SMS.SMSType',
          'MessageAttributes.entry.1.Value.DataType': 'String',
          'MessageAttributes.entry.1.Value.StringValue': 'Transactional',
          'MessageAttributes.entry.2.Name': 'AWS.SNS.SMS.SenderID',
          'MessageAttributes.entry.2.Value.DataType': 'String',
          'MessageAttributes.entry.2.Value.StringValue': 'Scribe',
        });
      },
    );

    test('tries a throttled 400 again', () async {
      provider.answers['/'] = (
        400,
        '<ErrorResponse><Error><Code>Throttling</Code></Error></ErrorResponse>',
      );
      final sender = SnsSender(
        AwsApi(
          region: 'eu-west-3',
          service: 'sns',
          credentials: AwsCredentialChain(
            environment: {
              'AWS_ACCESS_KEY_ID': 'AKIDEXAMPLE',
              'AWS_SECRET_ACCESS_KEY': 'secret',
            },
          ),
        ),
        region: 'eu-west-3',
        base: provider.uri.replace(path: '/'),
      );
      await expectLater(sender.send(message), throwsA(isA<CloudUnavailable>()));
    });
  });

  group('Vonage', () {
    VonageSender sender() => VonageSender(
      key: 'key',
      secret: 'secret',
      from: 'Scribe',
      base: provider.uri,
    );

    test(
      'posts the number without its plus, and unicode when needed',
      () async {
        provider.answers['/sms/json'] = (200, '{"messages":[{"status":"0"}]}');
        await sender().send(SmsMessage(to: '+33612345678', text: 'Code : é'));
        final request = provider.received.single;
        expect(request.headers['authorization'], basic('key', 'secret'));
        expect(request.form, {
          'from': 'Scribe',
          'to': '33612345678',
          'text': 'Code : é',
          'type': 'unicode',
        });
      },
    );

    test('reads the status of the message in a 200', () async {
      provider.answers['/sms/json'] = (200, '{"messages":[{"status":"1"}]}');
      await expectLater(
        sender().send(message),
        throwsA(isA<CloudUnavailable>()),
      );
      provider.answers['/sms/json'] = (200, '{"messages":[{"status":"7"}]}');
      await expectLater(sender().send(message), throwsA(isA<CloudRefusal>()));
    });
  });

  group('Brevo', () {
    test('posts a transactional message with the key in a header', () async {
      provider.answers['/v3/transactionalSMS/send'] = (201, '{}');
      await BrevoSender(
        key: 'xkeysib-1',
        sender: 'Scribe',
        base: provider.uri,
      ).send(message);
      final request = provider.received.single;
      expect(request.headers['api-key'], 'xkeysib-1');
      expect(request.json, {
        'sender': 'Scribe',
        'recipient': '33612345678',
        'content': 'Your code is 123456',
        'type': 'transactional',
      });
    });
  });

  group('OVHcloud', () {
    test('signs the job with the secret, on the time of the server', () async {
      provider.answers['/1.0/auth/time'] = (200, '1791677479');
      provider.answers['/1.0/sms/sms-ab1-1/jobs'] = (
        200,
        '{"ids":[1],"invalidReceivers":[]}',
      );
      await OvhSender(
        applicationKey: 'ak',
        applicationSecret: 'as',
        consumerKey: 'ck',
        service: 'sms-ab1-1',
        sender: 'Scribe',
        base: provider.uri,
      ).send(message);
      final job = provider.received.last;
      final timestamp = job.headers['x-ovh-timestamp']!;
      final expected = sha1.convert(
        utf8.encode(
          'as+ck+POST+${provider.uri.replace(path: '/1.0/sms/sms-ab1-1/jobs')}'
          '+${job.body}+$timestamp',
        ),
      );
      expect(job.headers['x-ovh-signature'], '\$1\$$expected');
      expect(
        (job.headers['x-ovh-application'], job.headers['x-ovh-consumer']),
        (
          'ak',
          'ck',
        ),
      );
      expect(job.json, containsPair('receivers', ['+33612345678']));
      expect(job.json, containsPair('noStopClause', true));
    });

    test(
      'refuses a number OVHcloud lists as invalid, though it answers 200',
      () async {
        provider.answers['/1.0/auth/time'] = (200, '1791677479');
        provider.answers['/1.0/sms/sms-ab1-1/jobs'] = (
          200,
          '{"ids":[],"invalidReceivers":["+33612345678"]}',
        );
        final sender = OvhSender(
          applicationKey: 'ak',
          applicationSecret: 'as',
          consumerKey: 'ck',
          service: 'sms-ab1-1',
          sender: 'Scribe',
          base: provider.uri,
        );
        await expectLater(sender.send(message), throwsA(isA<CloudRefusal>()));
      },
    );
  });
}
