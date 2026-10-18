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
import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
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
  }) : _applicationKey = applicationKey,
       _applicationSecret = applicationSecret,
       _consumerKey = consumerKey,
       _base = base ?? Uri.https('eu.api.ovh.com'),
       _client = client ?? CloudClient(timeout: providerTimeout);

  /// The SMS service of the account, such as `sms-ab12345-1`.
  final String service;

  /// The sender registered on the account that the messages come from.
  final String sender;

  /// The key of the application, sent with each call.
  final String _applicationKey;

  /// The secret of the application, which signs and never travels.
  final String _applicationSecret;

  /// The key of the consumer, limited to what it was granted.
  final String _consumerKey;

  /// The address of the API.
  final Uri _base;

  /// The client that sends each call.
  final CloudClient _client;

  /// The longest the read of the clock of OVHcloud waits, four seconds,
  /// so that it and the message fit together within `SmsCapability.limit`.
  static const Duration _clockTimeout = Duration(seconds: 4);

  /// How far the clock of OVHcloud is ahead of this one, in seconds, once
  /// read.
  int? _offset;

  @override
  Future<void> send(SmsMessage message) async {
    final uri = _base.replace(path: '/1.0/sms/$service/jobs');
    final body = jsonEncode({
      'message': message.text,
      'receivers': [message.to],
      'sender': sender,
      'noStopClause': true,
      'priority': 'high',
      'charset': 'UTF-8',
    });
    final timestamp =
        '${Clock.now().millisecondsSinceEpoch ~/ 1000 + await _serverOffset()}';
    final signature = sha1.convert(
      utf8.encode(
        [
          _applicationSecret,
          _consumerKey,
          'POST',
          '$uri',
          body,
          timestamp,
        ].join('+'),
      ),
    );
    final response = await _client.send(
      'POST',
      uri,
      headers: {
        'x-ovh-application': _applicationKey,
        'x-ovh-consumer': _consumerKey,
        'x-ovh-timestamp': timestamp,
        'x-ovh-signature': '\$1\$$signature',
        'content-type': 'application/json',
      },
      body: utf8.encode(body),
    );
    response.ensureSuccess('OVHcloud');
    if (response.json case {'invalidReceivers': [_, ...]}) {
      throw CloudRefusal(response.status, 'OVHcloud refused the number');
    }
  }

  /// The offset of the clock of OVHcloud, read at the first message and
  /// kept; a failed read keeps nothing, so the next message reads it
  /// again.
  Future<int> _serverOffset() async => _offset ??= await _readOffset();

  /// The seconds between the time `/1.0/auth/time` answers and this clock.
  ///
  /// Throws a [CloudUnavailable] when it cannot be read.
  Future<int> _readOffset() async {
    final response = await _client.send(
      'GET',
      _base.replace(path: '/1.0/auth/time'),
      timeout: _clockTimeout,
    );
    response.ensureSuccess('OVHcloud time');
    final server = int.tryParse(utf8.decode(response.bytes).trim());
    if (server == null) {
      throw const CloudUnavailable('OVHcloud answered no time');
    }
    return server - Clock.now().millisecondsSinceEpoch ~/ 1000;
  }

  @override
  void close() => _client.close();
}
