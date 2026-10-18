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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/sms/address/phone_number.dart';
import 'package:scribe/src/capabilities/messages/sms/sms_capability.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// One SMS to send: a number, a text, and the template that wrote it.
///
/// It is a `JsonModel`, so it waits in the queue of `SmsCapability` until an
/// instance hands it to the provider, and its identifier and its template
/// follow it into every log line of its delivery. Its JSON is sealed by
/// `SmsCapability.seal`, since a code must not be readable in the broker,
/// the dead letters or `__queue_outbox__`.
///
/// ```dart
/// final message = SmsMessage(to: '+33612345678', text: 'Your order left the shop.', template: 'order-shipped');
/// ```
@immutable
final class SmsMessage implements JsonModel {
  /// A message of [text] to [to], a number in the form E.164, written by
  /// [template] when given, named [id] or a new identifier.
  ///
  /// Throws an [ArgumentError] when [to] is not a number in the form E.164,
  /// or when [text] is empty or longer than [maxLength] characters.
  SmsMessage({
    required this.to,
    required this.text,
    this.template,
    String? id,
  }) : id = id ?? Identifier.next() {
    if (normalizePhone(to) != to) {
      throw ArgumentError.value(maskPhone(to), 'to', 'must be in form E.164');
    }
    if (text.isEmpty || text.length > maxLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must be 1 to $maxLength characters',
      );
    }
  }

  /// The message written in [json] by [toJson], once `SmsCapability.seal`
  /// opens it.
  ///
  /// Throws a [BindingError] before `SmsCapability.open`, an
  /// `UnknownSealKey` for a JSON sealed under a key the seal does not hold,
  /// and a [FormatException] for one that does not open otherwise.
  factory SmsMessage.fromJson(Map<String, Object?> json) =>
      SmsMessage._read(SmsCapability.seal.openJson(json, _queue));

  /// The message [json] holds in clear.
  factory SmsMessage._read(Map<String, Object?> json) => SmsMessage(
    id: json['id']! as String,
    to: json['to']! as String,
    text: json['text']! as String,
    template: json['template'] as String?,
  );

  /// The most characters a text may have: five segments of GSM text, of
  /// 153 characters each once a text is cut, ten of Unicode, of 67, far
  /// more than a code needs and far less than the 1600 a provider takes,
  /// so a text cannot run up a bill.
  static const int maxLength = 640;

  /// The identifier of the message, in every log line of its delivery.
  final String id;

  /// The number it goes to, in the form E.164.
  final String to;

  /// The text, which may carry a secret such as a code, and is therefore
  /// never written to a log.
  final String text;

  /// The name of the `@sms` template that wrote it, or null for a code of
  /// `auth`, which writes its own words.
  final String? template;

  /// The name of the queue a message waits in, the associated data of its
  /// seal, so that the JSON of an email does not open as an SMS.
  static const String _queue = 'sms';

  /// This message as the queue carries it, sealed by `SmsCapability.seal`:
  /// `{"sealed": "<key>.<ciphertext>"}`, which says nothing of its number
  /// or its text.
  ///
  /// Throws a [BindingError] before `SmsCapability.open`.
  @override
  Map<String, Object?> toJson() => SmsCapability.seal.sealJson({
    'id': id,
    'to': to,
    'text': text,
    'template': ?template,
  }, _queue);
}
