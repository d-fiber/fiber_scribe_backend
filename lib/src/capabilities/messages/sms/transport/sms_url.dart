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

import 'package:scribe/src/capabilities/messages/sms/address/phone_number.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/brevo_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/ovh_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/sns_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/twilio_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/drivers/vonage_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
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
  /// Throws a [ConfigurationError] naming `SMS_URL`, never quoting it,
  /// when the scheme is unknown or a setting the provider needs is missing
  /// or malformed.
  static SmsSender sender(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null) throw _invalid('an address such as twilio://...');
    final query = uri.queryParameters;
    final (user, password) = _credentials(uri);
    final base = _endpoint(query['endpoint'], uri.host);
    return switch (uri.scheme) {
      'twilio' => TwilioSender(
        account: _required(query['account'] ?? user, 'account'),
        user: _required(user, 'user'),
        secret: _required(password, 'secret'),
        from: _number(query['from']),
        messagingService: _onlyOne(
          query['messaging_service'],
          query['from'],
          'from or messaging_service',
        ),
        base: base,
      ),
      'sns' => SnsSender(
        AwsApi(
          region: _region(uri.host),
          service: 'sns',
          credentials: AwsCredentialChain(
            environment: user == null
                ? null
                : {
                    'AWS_ACCESS_KEY_ID': user,
                    'AWS_SECRET_ACCESS_KEY': _required(password, 'secret'),
                  },
          ),
        ),
        region: _region(uri.host),
        senderId: _senderId(query['sender_id']),
        origination: _number(query['origination']),
        base: _endpoint(query['endpoint'], ''),
      ),
      'vonage' => VonageSender(
        key: _required(user, 'key'),
        secret: _required(password, 'secret'),
        from: _required(_number(query['from']), 'from'),
        base: base,
      ),
      'brevo' => BrevoSender(
        key: _required(user, 'key'),
        sender: _required(query['sender'], 'sender'),
        base: base,
      ),
      'ovh' => OvhSender(
        applicationKey: _required(user, 'application key'),
        applicationSecret: _required(password, 'application secret'),
        consumerKey: _required(query['consumer'], 'consumer'),
        service: _required(query['service'], 'service'),
        sender: _required(query['sender'], 'sender'),
        base: base ?? Uri.https(uri.host.isEmpty ? 'eu.api.ovh.com' : uri.host),
      ),
      _ => throw ConfigurationError.unsupportedScheme(
        'SMS_URL',
        'twilio://, sns://, vonage://, brevo:// or ovh://',
      ),
    };
  }

  /// The user and the password of [uri], decoded, each null when absent.
  static (String?, String?) _credentials(Uri uri) {
    if (uri.userInfo.isEmpty) return (null, null);
    final colon = uri.userInfo.indexOf(':');
    final user = colon < 0 ? uri.userInfo : uri.userInfo.substring(0, colon);
    final password = colon < 0 ? null : uri.userInfo.substring(colon + 1);
    return (
      Uri.decodeComponent(user),
      password == null ? null : Uri.decodeComponent(password),
    );
  }

  /// The address the driver calls: [endpoint] when given, https on [host]
  /// when it names one, or null for the provider's own.
  ///
  /// Throws a [ConfigurationError] for an endpoint that is not https, or
  /// http on this machine.
  static Uri? _endpoint(String? endpoint, String host) {
    if (endpoint == null) return host.isEmpty ? null : Uri.https(host);
    final parsed = Uri.tryParse(endpoint);
    final local = {'localhost', '127.0.0.1', '::1'}.contains(parsed?.host);
    if (parsed == null ||
        !(parsed.scheme == 'https' || (parsed.scheme == 'http' && local))) {
      throw _invalid('an https endpoint, or http on this machine');
    }
    return parsed;
  }

  /// [value], or a [ConfigurationError] naming [setting] when it is absent
  /// or empty.
  static String _required(String? value, String setting) =>
      value == null || value.isEmpty
      ? throw _invalid('an address with its $setting')
      : value;

  /// [one], when exactly one of [one] and [other] is given; null when only
  /// [other] is.
  ///
  /// Throws a [ConfigurationError] naming [settings] when both or neither
  /// are.
  static String? _onlyOne(String? one, String? other, String settings) {
    if ((one == null) == (other == null)) {
      throw _invalid('an address with exactly one of $settings');
    }
    return one;
  }

  /// The number [value] spells, its `+` read back when the query turned it
  /// into a space, a name such as `Scribe` kept as it is, or null.
  static String? _number(String? value) {
    if (value == null) return null;
    final restored = value.startsWith(' ') ? '+${value.substring(1)}' : value;
    if (!restored.startsWith('+')) return restored;
    return normalizePhone(restored) ??
        (throw _invalid('a number in form E.164, such as +15005550006'));
  }

  /// The region [host] names, such as `eu-west-3`.
  ///
  /// Throws a [ConfigurationError] when it does not look like one.
  static String _region(String host) =>
      RegExp(r'^[a-z]{2}(-[a-z]+)+-\d$').hasMatch(host)
      ? host
      : throw _invalid('sns://<region>, such as sns://eu-west-3');

  /// The sender name of SNS, 3 to 11 letters, digits or dashes with a
  /// letter among them, or null.
  static String? _senderId(String? value) {
    if (value == null) return null;
    final valid =
        RegExp(r'^[A-Za-z0-9-]{3,11}$').hasMatch(value) &&
        value.contains(RegExp('[A-Za-z]'));
    return valid ? value : throw _invalid('a sender_id of 3 to 11 letters');
  }

  /// The error that says `SMS_URL` is not [expected].
  static ConfigurationError _invalid(String expected) =>
      ConfigurationError.invalid('SMS_URL', expected);
}
