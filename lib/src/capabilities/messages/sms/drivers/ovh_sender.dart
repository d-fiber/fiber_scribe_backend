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

/// The SMS of OVHcloud, sent as a job of its SMS service.
///
/// One call per message: `POST /1.0/sms/<service>/jobs`, a JSON body with
/// `message`, `receivers`, `sender`, `noStopClause`, since a code is not
/// marketing, `priority` set to `high`, and `charset` to `UTF-8`. OVHcloud
/// signs a call with the application secret, never sent: the header
/// `X-Ovh-Signature` is `$1$` and the SHA-1 of the application secret, the
/// consumer key, the method, the whole address, the body and the
/// timestamp, joined by `+`. The timestamp is the server's: its offset
/// from this clock is read once from `/1.0/auth/time`, which needs no
/// credentials.
///
/// OVHcloud answers 200 even when it refuses a number, which it lists in
/// `invalidReceivers`; that is a refusal for good. A 429 or a 5xx is tried
/// again.
///
/// ```dart
/// final sender = OvhSender(
///   applicationKey: 'ak', applicationSecret: 'as', consumerKey: 'ck',
///   service: 'sms-ab12345-1', sender: 'Scribe',
/// );
/// ```
final class OvhSender implements SmsSender {
  /// A sender of the SMS [service], signing with [applicationKey],
  /// [applicationSecret] and [consumerKey], naming itself [sender], at
  /// [base], the European API by default.
  OvhSender({
    required String applicationKey,
    required String applicationSecret,
    required String consumerKey,
    required this.service,
    required this.sender,
    Uri? base,
    CloudClient? client,
  }) : _client = client ?? CloudClient(timeout: providerTimeout) {
    _driver = SmsDriverHandle.ovh(
      _client.engine,
      base: base ?? Uri.https('eu.api.ovh.com'),
      applicationKey: applicationKey,
      applicationSecret: applicationSecret,
      consumerKey: consumerKey,
      service: service,
      sender: sender,
    );
  }

  /// The SMS service of the account, such as `sms-ab12345-1`.
  final String service;

  /// The sender registered on the account that the messages come from.
  final String sender;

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
