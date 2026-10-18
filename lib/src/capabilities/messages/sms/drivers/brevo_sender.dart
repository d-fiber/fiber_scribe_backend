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

import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';

/// The SMS of Brevo, sent through its transactional SMS endpoint.
///
/// One call per message: `POST /v3/transactionalSMS/send`, a JSON body with
/// `sender`, `recipient` (the number without its `+`), `content` and
/// `type` set to `transactional`, the key in the `api-key` header. A 201
/// is taken, a 429 or a 5xx is tried again, and anything else, a key
/// refused or no credit left, is a refusal for good.
///
/// ```dart
/// final sender = BrevoSender(key: 'xkeysib-...', sender: 'Scribe');
/// ```
final class BrevoSender implements SmsSender {
  /// A sender signing in with [key], naming itself [sender], at [base].
  BrevoSender({
    required String key,
    required this.sender,
    Uri? base,
    CloudClient? client,
  }) : _key = key,
       _base = base ?? Uri.https('api.brevo.com'),
       _client = client ?? CloudClient(timeout: providerTimeout);

  /// The name the messages come from, 11 letters or digits at most, or a
  /// number of 15 digits at most.
  final String sender;

  /// The key of the account.
  final String _key;

  /// The address of the API.
  final Uri _base;

  /// The client that sends each call.
  final CloudClient _client;

  @override
  Future<void> send(SmsMessage message) async {
    final response = await _client.send(
      'POST',
      _base.replace(path: '/v3/transactionalSMS/send'),
      headers: {
        'api-key': _key,
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: utf8.encode(
        jsonEncode({
          'sender': sender,
          'recipient': message.to.substring(1),
          'content': message.text,
          'type': 'transactional',
        }),
      ),
    );
    response.ensureSuccess('Brevo');
  }

  @override
  void close() => _client.close();
}
