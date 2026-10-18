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
import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/capabilities/messages/sms/sms_client.dart';

/// The SMS a test sent, caught before the queue, each with the template
/// and the data it was sent with.
///
/// A test of a feature that sends an SMS wants to know that the right
/// message went to the right number with the right data, not to read a
/// sealed message out of a queue. The outbox keeps the typed data, so a
/// test checks `sent.data.id` rather than a word of a text.
///
/// Once `SmsCapability.fake` has installed it, `SmsClient.send` records
/// each message here instead of pushing it to the queue, and so do the
/// codes `auth` sends, which [messages] lists without a template; nothing
/// is delivered, and no queue nor provider is needed.
///
/// ```dart
/// final outbox = SmsCapability.fake();
/// await Sms.loginAlert.send(account);
///
/// final sent = outbox.sent(Sms.loginAlert).single;
/// expect(sent.to, '+33612345678');
/// expect(sent.data.id, account.id);
/// ```
final class SmsOutbox {
  /// The messages caught, oldest first, each with its template and data,
  /// or neither for a code of `auth`.
  final List<(SmsClient<Object?>?, Object?, SmsMessage)> _sent = [];

  /// The messages [template] sent, oldest first, each with its data typed
  /// as the template's.
  List<SentSms<T>> sent<T>(SmsClient<T> template) => [
    for (final (sender, data, message) in _sent)
      if (identical(sender, template)) SentSms<T>(template, data as T, message),
  ];

  /// Every message sent, by a template or by `auth`, oldest first.
  List<SmsMessage> get messages => [
    for (final (_, _, message) in _sent) message,
  ];

  /// Whether no message was sent.
  bool get isEmpty => _sent.isEmpty;

  /// Records that [template] sent [message], made of [data].
  ///
  /// `SmsClient.send` calls it in place of the queue once the outbox is
  /// installed.
  @internal
  void record<T>(SmsClient<T> template, T data, SmsMessage message) =>
      _sent.add((template, data, message));

  /// Records [message], a code `auth` wrote without a template.
  @internal
  void recordCode(SmsMessage message) => _sent.add((null, null, message));
}

/// One SMS of an [SmsOutbox]: the template, its data, and the message it
/// made.
@immutable
final class SentSms<T> {
  /// The [message] [template] made of [data].
  const SentSms(this.template, this.data, this.message);

  /// The template that sent it.
  final SmsClient<T> template;

  /// The data it was sent with, typed as its template's.
  final T data;

  /// The message as it would have entered the queue.
  final SmsMessage message;

  /// Its number, in the form E.164.
  String get to => message.to;

  /// Its text.
  String get text => message.text;
}
