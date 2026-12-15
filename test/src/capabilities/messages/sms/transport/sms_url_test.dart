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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/brevo_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/ovh_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/sns_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/twilio_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/drivers/vonage_sender.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/sms/transport/sms_url.dart';
import 'package:test/test.dart';

Matcher _naming(String variable) => isA<ConfigurationError>().having(
  (error) => error.toString(),
  'message',
  allOf(contains(variable), isNot(contains('secret-value'))),
);

void main() {
  test('builds the sender of each provider its scheme names', () {
    final twilio = SmsUrl.sender(
      'twilio://SK1:secret-value@api.twilio.com?account=AC1&from=+15005550006',
    );
    expect(
      twilio,
      isA<TwilioSender>().having((s) => s.account, 'account', 'AC1').having((s) => s.from, 'from', '+15005550006'),
    );
    expect(
      SmsUrl.sender('sns://eu-west-3?sender_id=Scribe'),
      isA<SnsSender>().having((s) => s.senderId, 'senderId', 'Scribe'),
    );
    expect(
      SmsUrl.sender('vonage://key:secret-value@rest.nexmo.com?from=Scribe'),
      isA<VonageSender>().having((s) => s.from, 'from', 'Scribe'),
    );
    expect(
      SmsUrl.sender('brevo://xkeysib-1@api.brevo.com?sender=Scribe'),
      isA<BrevoSender>().having((s) => s.sender, 'sender', 'Scribe'),
    );
    expect(
      SmsUrl.sender(
        'ovh://ak:secret-value@eu.api.ovh.com?consumer=ck&service=sms-ab1-1&sender=Scribe',
      ),
      isA<OvhSender>().having((s) => s.service, 'service', 'sms-ab1-1'),
    );
  });

  test('reads a number whose plus was not encoded', () {
    final sender = SmsUrl.sender(
      'twilio://SK1:secret-value@?account=AC1&from=%2B15005550006',
    );
    expect((sender as TwilioSender).from, '+15005550006');
  });

  test('refuses an address that misses what its provider needs', () {
    for (final raw in [
      'carrier-pigeon://somewhere',
      'twilio://SK1:secret-value@?account=AC1',
      'twilio://SK1:secret-value@?account=AC1&from=%2B1500&messaging_service=MG1',
      'sns://not-a-region',
      'sns://eu-west-3?sender_id=x',
      'vonage://key@?from=Scribe',
      'brevo://xkeysib-1@',
      'ovh://ak:secret-value@?service=sms-1&sender=Scribe',
    ]) {
      expect(
        () => SmsUrl.sender(raw),
        throwsA(_naming('SMS_URL')),
        reason: raw,
      );
    }
  });

  test('sends credentials in clear to this machine only', () {
    expect(
      SmsUrl.sender('brevo://k@?sender=Scribe&endpoint=http://127.0.0.1:9'),
      isA<BrevoSender>(),
    );
    expect(
      () => SmsUrl.sender('brevo://k@?sender=Scribe&endpoint=http://example.com'),
      throwsA(_naming('SMS_URL')),
    );
  });
}
