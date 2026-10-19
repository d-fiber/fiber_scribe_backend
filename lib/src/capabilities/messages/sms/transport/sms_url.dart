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

import 'package:engine/kit.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/brevo_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/ovh_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/sns_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/twilio_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/vonage_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:scribe/src/process/config/kit_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The provider of SMS that `SMS_URL` names, and the sender that reaches it.
///
/// A project changes provider by changing one variable, as it changes its
/// database or its queue: the scheme names the provider, the user and
/// password of the address carry its credentials, and the query its
/// settings. A number in the query is written with its `+`, or `%2B`.
///
/// | Address | Provider |
/// | --- | --- |
/// | `twilio://KEY_SID:KEY_SECRET@api.twilio.com?account=AC...&from=+15005550006` | Twilio, from a number, or `messaging_service=MG...` instead of `from` |
/// | `sns://eu-west-3?sender_id=Scribe` | Amazon SNS, with the keys of the container, or `sns://KEY:SECRET@eu-west-3`; `origination=+...` picks the number |
/// | `vonage://KEY:SECRET@rest.nexmo.com?from=Scribe` | Vonage |
/// | `brevo://API_KEY@api.brevo.com?sender=Scribe` | Brevo |
/// | `ovh://APP_KEY:APP_SECRET@eu.api.ovh.com?consumer=CK&service=sms-ab12345-1&sender=Scribe` | OVHcloud, `ca.api.ovh.com` for Canada |
///
/// The host of Twilio, Vonage and Brevo may be left out. `endpoint` points
/// any driver at another address, an emulator or a test: https anywhere,
/// http only on this machine, so that credentials never travel in clear.
///
/// ```dart
/// final sender = SmsUrl.sender(Environment.current.get<String>('SMS_URL'));
/// ```
abstract final class SmsUrl {
  /// The sender of the provider [raw] names.
  ///
  /// The kit reads the address, so that a server in any language accepts
  /// and refuses the same ones; this only builds the driver it names.
  ///
  /// Throws a [ConfigurationError] naming `SMS_URL`, never quoting it,
  /// when the scheme is unknown or a setting the provider needs is missing
  /// or malformed.
  static SmsSender sender(String raw) =>
      switch (configuredAddress(() => readSmsAddress(raw))) {
        final TwilioAddress twilio => TwilioSender(
          account: twilio.account,
          user: twilio.user,
          secret: twilio.secret,
          from: twilio.from,
          messagingService: twilio.messagingService,
          base: twilio.endpoint,
        ),
        final SnsAddress sns => SnsSender(
          AwsApi(
            region: sns.region,
            service: 'sns',
            credentials: AwsCredentialChain(
              environment: switch ((sns.accessKey, sns.secretKey)) {
                (final String key, final String secret) => {
                  'AWS_ACCESS_KEY_ID': key,
                  'AWS_SECRET_ACCESS_KEY': secret,
                },
                _ => null,
              },
            ),
          ),
          region: sns.region,
          senderId: sns.senderId,
          origination: sns.origination,
          base: sns.endpoint,
        ),
        final VonageAddress vonage => VonageSender(
          key: vonage.key,
          secret: vonage.secret,
          from: vonage.from,
          base: vonage.endpoint,
        ),
        final BrevoAddress brevo => BrevoSender(
          key: brevo.key,
          sender: brevo.sender,
          base: brevo.endpoint,
        ),
        final OvhAddress ovh => OvhSender(
          applicationKey: ovh.applicationKey,
          applicationSecret: ovh.applicationSecret,
          consumerKey: ovh.consumer,
          service: ovh.service,
          sender: ovh.sender,
          base: ovh.endpoint,
        ),
      };
}
