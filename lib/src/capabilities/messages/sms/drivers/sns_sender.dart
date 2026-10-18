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
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';

/// The SMS of Amazon SNS, sent by publishing to a phone number.
///
/// One call per message: the action `Publish` of the query API, version
/// `2010-03-31`, with `PhoneNumber`, `Message`, and the attribute
/// `AWS.SNS.SMS.SMSType` set to `Transactional`, the type AWS routes for
/// codes. A sender identifier and an origination number are added when the
/// address gives them. The call is signed with Signature Version 4 by the
/// keys of the address, or the chain of the container. AWS answers a
/// throttled call with a 400 whose code says so; it is tried again like a
/// 429 or a 5xx.
///
/// ```dart
/// final sender = SnsSender(AwsApi(region: 'eu-west-3', service: 'sns'), region: 'eu-west-3', senderId: 'Scribe');
/// ```
final class SnsSender implements SmsSender {
  /// A sender through the signed API it is given, SNS in [region], naming
  /// itself [senderId] and sending from [origination] when given, at
  /// [base].
  SnsSender(
    this._api, {
    required String region,
    this.senderId,
    this.origination,
    Uri? base,
  }) : _base = base ?? Uri.https('sns.$region.amazonaws.com', '/');

  /// The alphanumeric name shown as the sender where the country allows
  /// it, 3 to 11 letters, digits or dashes, or null.
  final String? senderId;

  /// The number the messages come from, or null for the pool of AWS.
  final String? origination;

  /// SNS in its region, every call signed.
  final AwsApi _api;

  /// The address of the API.
  final Uri _base;

  @override
  Future<void> send(SmsMessage message) async {
    final attributes = [
      ('AWS.SNS.SMS.SMSType', 'Transactional'),
      if (senderId case final id?) ('AWS.SNS.SMS.SenderID', id),
      if (origination case final number?)
        ('AWS.MM.SMS.OriginationNumber', number),
    ];
    final response = await _api.send(
      'POST',
      _base,
      timeout: providerTimeout,
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: utf8.encode(
        Uri(
          queryParameters: {
            'Action': 'Publish',
            'Version': '2010-03-31',
            'PhoneNumber': message.to,
            'Message': message.text,
            for (final (index, (name, value)) in attributes.indexed) ...{
              'MessageAttributes.entry.${index + 1}.Name': name,
              'MessageAttributes.entry.${index + 1}.Value.DataType': 'String',
              'MessageAttributes.entry.${index + 1}.Value.StringValue': value,
            },
          },
        ).query,
      ),
    );
    if (response.status == 400 &&
        utf8.decode(response.bytes, allowMalformed: true).contains('Throttl')) {
      throw const CloudUnavailable('SNS throttled the message');
    }
    response.ensureSuccess('SNS');
  }

  @override
  void close() => _api.close();
}
