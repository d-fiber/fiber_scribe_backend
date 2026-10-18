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
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';

/// The SMS of Vonage, sent through its SMS API.
///
/// One call per message: `POST /sms/json`, a form with `from`, `to` and
/// `text`, and `type=unicode` when the text holds a character beyond ASCII,
/// the credentials in an HTTP Basic header rather than in the body. Vonage
/// answers 200 whatever happened and gives a status per message: `0` is
/// taken, `1` (throttled) and `5` (internal error) are tried again, and any
/// other status, a number barred or credentials refused, is a refusal for
/// good.
///
/// ```dart
/// final sender = VonageSender(key: 'abcd1234', secret: 'the secret', from: 'Scribe');
/// ```
final class VonageSender implements SmsSender {
  /// A sender signing in with [key] and [secret], sending from [from], a
  /// number or a name, at [base].
  VonageSender({
    required String key,
    required String secret,
    required this.from,
    Uri? base,
    CloudClient? client,
  }) : _authorization = 'Basic ${base64.encode(utf8.encode('$key:$secret'))}',
       _base = base ?? Uri.https('rest.nexmo.com'),
       _client = client ?? CloudClient(timeout: providerTimeout);

  /// The number or the name the messages come from.
  final String from;

  /// The HTTP Basic header of the credentials.
  final String _authorization;

  /// The address of the API.
  final Uri _base;

  /// The client that sends each call.
  final CloudClient _client;

  /// The statuses of a message that the same call may pass later.
  static const Set<String> _temporary = {'1', '5'};

  @override
  Future<void> send(SmsMessage message) async {
    final response = await _client.send(
      'POST',
      _base.replace(path: '/sms/json'),
      headers: {
        'authorization': _authorization,
        'content-type': 'application/x-www-form-urlencoded',
      },
      body: utf8.encode(
        Uri(
          queryParameters: {
            'from': from,
            'to': message.to.substring(1),
            'text': message.text,
            if (message.text.runes.any((rune) => rune > 0x7f))
              'type': 'unicode',
          },
        ).query,
      ),
    );
    response.ensureSuccess('Vonage');
    final status = switch (response.json) {
      {'messages': [{'status': final String status}, ...]} => status,
      _ => null,
    };
    if (status == '0') return;
    if (_temporary.contains(status)) {
      throw CloudUnavailable('Vonage answered the status $status');
    }
    throw CloudRefusal(response.status, 'Vonage answered the status $status');
  }

  @override
  void close() => _client.close();
}
