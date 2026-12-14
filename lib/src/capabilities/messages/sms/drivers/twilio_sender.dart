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

import 'package:engine/services.dart' show SmsDriverHandle;
import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The SMS of Twilio, sent through its Messages resource.
///
/// One call per message: `POST /2010-04-01/Accounts/<account>/Messages.json`,
/// a form with `To`, `Body`, and `From` or `MessagingServiceSid`, the
/// credentials in an HTTP Basic header. Twilio advises an API key and its
/// secret rather than the auth token of the account, since a key can be
/// revoked alone; both work. A 201 is taken, a 429 or a 5xx is tried again,
/// anything else is refused for good.
///
/// ```dart
/// final sender = TwilioSender(
///   account: 'ACXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX',
///   user: 'SKXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX',
///   secret: 'the key secret',
///   from: '+15005550006',
/// );
/// ```
final class TwilioSender implements SmsSender {
  /// A sender for the [account] of Twilio, signing in as [user] with
  /// [secret], sending from the number [from] or through the messaging
  /// service [messagingService], at [base].
  ///
  /// Throws an [ArgumentError] unless exactly one of [from] and
  /// [messagingService] is given.
  TwilioSender({
    required this.account,
    required String user,
    required String secret,
    this.from,
    this.messagingService,
    Uri? base,
    CloudClient? client,
  }) : _client = client ?? CloudClient(timeout: providerTimeout) {
    _driver = SmsDriverHandle.twilio(
      _client.engine,
      base: base ?? Uri.https('api.twilio.com'),
      account: account,
      user: user,
      secret: secret,
      from: from,
      messagingService: messagingService,
    );
  }

  /// The identifier of the account, `AC` and 32 hexadecimal digits.
  final String account;

  /// The number the messages come from, or null with [messagingService].
  final String? from;

  /// The messaging service that chooses the number, or null with [from].
  final String? messagingService;

  /// The client each call goes through.
  final CloudClient _client;

  /// The driver in Rust that writes, sends and reads each call.
  late final SmsDriverHandle _driver;

  @override
  Future<void> send(SmsMessage message) => cloudCall(
    () => _driver.send(
      to: message.to,
      text: message.text,
      now: Clock.now(),
      trace: traceHeaders(const {}),
    ),
  );

  @override
  void close() => _client.close();
}
