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
import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/capabilities/messages/sms/sms_capability.dart';
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/capabilities/shared/name_rule.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// An SMS the project writes once and sends with different data.
///
/// What an SMS says and whom it reaches belong to the product, and the
/// data that fills them changes with each send. A template keeps the two
/// apart: written once, in the project, typed by its data, so that a send
/// with the wrong data does not compile, and a route never writes a number
/// or a text by hand.
///
/// A template holds a name, unique in the project, which the outbox of a
/// test and every log line of a delivery carry, and what its
/// [SmsClientBuilder] was given by cascade: where the number is read in
/// the data, and the text computed from it.
///
/// A project declares it as a top-level function annotated `@sms`, whose
/// name, in kebab case, names the template, and which configures an
/// [SmsClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Sms.loginAlert` in `lib/gen/capabilities/sms.dart`, typed by the
/// return of the function, and [send] queues the message from anywhere
/// once `SMS_URL` is set.
///
/// ```dart
/// @sms
/// SmsClient<Account> loginAlert(SmsClientBuilder<Account> s) => s
///   ..to((account) => account.phone)
///   ..text((account) => 'New sign-in on your account.');
///
/// await Sms.loginAlert.send(account);
/// ```
final class SmsClient<T> {
  /// A template named [name], which only [SmsClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter.
  SmsClient._(String name) : name = _names.check(name);

  /// The rule of the names of templates, as long as those of the emails.
  static const NameRule _names = NameRule(min: 3, max: 63);

  /// The name of this template, unique in the project.
  final String name;

  /// The number of each message, read in its data, or null until
  /// [SmsClientBuilder.to] gives it.
  String Function(T data)? _to;

  /// The text of each message, from its data, or null until
  /// [SmsClientBuilder.text] gives it.
  String Function(T data)? _text;

  /// The guard that refuses a setting given twice, or after this template
  /// sent a message.
  late final DeclarationSeal _seal = DeclarationSeal(
    'template',
    name,
    sealed: 'has sent an SMS',
  );

  /// Writes the message of [data] and puts it in the queue of the SMS,
  /// sealed, to be sent by the next free instance, and returns once it
  /// waits there.
  ///
  /// The number is normalised to the form E.164 first. After
  /// `SmsCapability.fake`, the message goes to the outbox instead of the
  /// queue. The first send seals this template.
  ///
  /// Throws a [StateError] for a template without a number or a text; an
  /// [ArgumentError] when the number of [data] is not in international
  /// form, or its text is empty or longer than `SmsMessage.maxLength`; and
  /// a [BindingError] when `SMS_URL` is not set and no test faked the SMS.
  ///
  /// ```dart
  /// await Sms.loginAlert.send(account);
  /// ```
  Future<void> send(T data) async {
    final message = render(data);
    final outbox = SmsCapability.outbox;
    if (outbox != null) return outbox.record(this, data, message);
    await SmsCapability.push(message);
  }

  /// The message this template makes of [data], its number normalised.
  ///
  /// [send] calls it before it queues the message; it seals this template.
  /// Throws what [send] throws, except the [BindingError].
  @internal
  SmsMessage render(T data) {
    _seal.seal();
    final to =
        _to ??
        (throw StateError(
          'The template $name has no number: give it one with ..to(...).',
        ));
    final text =
        _text ??
        (throw StateError(
          'The template $name has no text: give it one with ..text(...).',
        ));
    final phone = to(data);
    final number =
        normalizePhone(phone) ??
        (throw ArgumentError.value(
          maskPhone(phone),
          'to',
          'must be in form E.164',
        ));
    return SmsMessage(to: number, text: text(data), template: name);
  }
}

/// The settings of an SMS template, which its declaration writes by
/// cascade before the template sends its first message: where the number
/// is read in the data, and the text, both required.
///
/// What an SMS says and whom it reaches belong to its declaration, written
/// once where the template is named, not to the route that sends it: a
/// route that wrote a number by hand could text a stranger, and one that
/// changed a text would change it for no other sender. The declaring
/// function receives this builder and returns it as the [SmsClient] it is,
/// so the member the generator writes, typed by that return, sends and
/// offers none of the settings.
///
/// The generated code builds it with the name only. Each setting is given
/// once, and a setting given once the template has sent a message is
/// refused.
///
/// ```dart
/// @sms
/// SmsClient<Account> loginAlert(SmsClientBuilder<Account> s) => s
///   ..to((account) => account.phone)
///   ..text((account) => 'New sign-in on your account.');
/// ```
final class SmsClientBuilder<T> extends SmsClient<T> {
  /// The settings of the template named [name], which the generated code
  /// passes.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter.
  SmsClientBuilder(super.name) : super._();

  /// Reads the number of every message of this template in its data, in
  /// international form, with its `+` and spaces or dashes if any.
  ///
  /// It is required: a send of a template without one throws a
  /// [StateError].
  ///
  /// ```dart
  /// s..to((account) => account.phone);
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second number, and a
  /// [StateError] once this template has sent a message.
  void to(String Function(T data) to) {
    _seal.check('number', _to);
    _to = to;
  }

  /// Computes the text of every message of this template from its data,
  /// 1 to `SmsMessage.maxLength` characters.
  ///
  /// It is required: a send of a template without one throws a
  /// [StateError]. The text never reaches a log, so it may carry a code.
  ///
  /// ```dart
  /// s..text((order) => 'Your order ${order.reference} left the shop.');
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second text, and a
  /// [StateError] once this template has sent a message.
  void text(String Function(T data) text) {
    _seal.check('text', _text);
    _text = text;
  }
}
