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
import 'package:scribe/src/capabilities/messages/sms/testing/sms_outbox.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_sender.dart';
import 'package:scribe/src/capabilities/messages/sms/transport/sms_url.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The journal of the SMS, whose lines carry the scope `sms` and never a
/// text nor a whole number.
const Logger _log = Logger('sms');

/// The SMS of the server: the provider `SMS_URL` names, the queue the
/// messages wait in, and their delivery.
///
/// A code sent by SMS must never slow the request that asks for it, and
/// must survive a provider that is down for a minute. [send] takes the
/// message at once and puts it in [queue], from which any instance hands it
/// to the provider: a provider that is down or overloaded is tried again,
/// a few times only since a code expires in minutes, and a refusal for
/// good, a number the provider cannot reach, is logged and dropped.
///
/// The provider is chosen by the address alone (`SmsUrl`): Twilio, Amazon
/// SNS, Vonage, Brevo or OVHcloud, so a project changes provider without
/// touching its code. On a staging server, `SMS_ALLOW` holds back every
/// number outside its prefixes, so a test never texts a stranger.
///
/// A project writes none of the opening: when `SMS_URL` is set, the
/// generated server opens it, gives [queue] to `QueueCapability.open`,
/// which then requires `QUEUE_URL`, and `closeOnSignal` calls [close].
/// A project sends its messages through the templates it declares,
/// each an `SmsClient` that pushes here; `auth` sends its codes
/// through [send], which no project calls.
///
/// ```dart
/// final orderShipped = SmsClientBuilder<Order>('order-shipped')
///   ..to((order) => order.phone)
///   ..text((order) => 'Your order ${order.reference} left the shop.');
///
/// await Sms.orderShipped.send(order);
/// ```
abstract final class SmsCapability {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _SmsState _state = _SmsState();

  /// The longest one message may take to reach its provider, twenty-five
  /// seconds, under the thirty seconds the queue gives it.
  ///
  /// Past the thirty seconds, the queue counts the try as failed and sends
  /// the message again while the first call may still be under way. The
  /// drivers bound each call well within this limit, the time OVHcloud
  /// reads before its first message included; a provider that still holds
  /// a call past it is reported as a `CloudTimeout`, which the queue tries
  /// again.
  static const Duration limit = Duration(seconds: 25);

  /// How long the mark of a message the provider took is kept, a day, far
  /// longer than a queue takes to deliver a message again after an
  /// instance died.
  static const Duration sentLifetime = Duration(days: 1);

  /// The queue the messages wait in, consumed by every instance.
  ///
  /// Each message waits sealed by [seal], number and text included, since
  /// `SmsMessage.toJson` writes it so: a code must not be readable in the
  /// broker, its dead letters or a dump of the outbox, and one that does
  /// not open is buried at once in the dead letters. Four messages go at a
  /// time per instance, each has thirty seconds, and a provider that cannot
  /// take one is tried three more times, five seconds after the first
  /// failure and up to a minute: past that, a code would expire before it
  /// arrives. A message the provider took is marked `sms:sent:<id>` in the
  /// cache store for [sentLifetime], and a retry that finds the mark sends
  /// nothing, since no provider takes a key that would let it refuse a
  /// second copy; it may still reach its number twice when an instance dies
  /// between the provider's answer and the mark.
  static final QueueClient<SmsMessage> queue = _registered(
    QueueClientBuilder<SmsMessage>('sms')
      ..handle((message) => deliver(message.data))
      ..concurrency(4)
      ..retries(3)
      ..backoff(const Duration(seconds: 5), max: const Duration(minutes: 1))
      ..timeout(const Duration(seconds: 30)),
  );

  /// [queue], once [SmsMessage] is registered with `Models`.
  static QueueClient<SmsMessage> _registered(
    QueueClientBuilder<SmsMessage> queue,
  ) {
    Models.register<SmsMessage>(SmsMessage.fromJson);
    return queue;
  }

  /// The seal of the messages that wait in [queue], which
  /// `SmsMessage.toJson` and `SmsMessage.fromJson` use.
  ///
  /// Throws a [BindingError] before [open].
  @internal
  static JobSeal get seal =>
      _state.seal ?? (throw BindingError('sms', 'SmsCapability.open'));

  /// Opens the provider [url] names, texting only the numbers that start
  /// with one of [allow] when given.
  ///
  /// The messages wait in [queue] sealed by the keys of
  /// `DATABASE_ENCRYPTION_KEYS` ([JobSeal.fromEnvironment]). Throws a
  /// [ConfigurationError] naming `SMS_URL` when [url] is not usable,
  /// naming `SMS_ALLOW` when a prefix is not `+` and digits, and naming
  /// `DATABASE_ENCRYPTION_KEYS` when it is not set or malformed, so a
  /// server never queues a code in clear.
  static void open(String url, {List<String>? allow}) {
    for (final prefix in allow ?? const <String>[]) {
      if (!RegExp(r'^\+\d{1,14}$').hasMatch(prefix)) {
        throw ConfigurationError.invalid(
          'SMS_ALLOW',
          'prefixes of numbers, such as +33612',
        );
      }
    }
    openWith(
      SmsUrl.sender(url),
      allow: allow,
      seal: JobSeal.fromEnvironment(),
    );
  }

  /// Opens [sender], which tests pass directly, texting only the numbers
  /// that start with one of [allow] when given, and sealing the messages
  /// of [queue] with [seal].
  ///
  /// Without [seal], a [JobSeal.ephemeral] seals them, which only this
  /// process opens. [deliver] waits for the provider [maxWait] at most,
  /// [limit] unless a test gives a shorter one.
  static void openWith(
    SmsSender sender, {
    List<String>? allow,
    JobSeal? seal,
    @visibleForTesting Duration maxWait = limit,
  }) {
    _state.sender?.close();
    _state.sender = sender;
    _state.limit = maxWait;
    _state.seal = seal ?? JobSeal.ephemeral();
    _state.allowed = allow;
    _log.info('opened', fields: {'allow': ?allow});
  }

  /// The outbox of [fake], which `SmsClient.send` records into instead of
  /// [push], or null outside tests.
  @internal
  static SmsOutbox? get outbox => _state.outbox;

  /// Puts a code of `auth`, [text] to [to], in [queue], or in the outbox of
  /// [fake], and returns once it waits there.
  ///
  /// `auth` writes the words of its codes from the role and the site, which
  /// no declaration of a project knows, so it sends them here rather than
  /// through an `SmsClient`; a project sends with the templates it declares.
  /// [to] is normalised to the form E.164 first. Throws an [ArgumentError]
  /// when it is not a number in international form, or when [text] is
  /// empty or longer than `SmsMessage.maxLength`; throws a [BindingError]
  /// when the SMS are not open and no test called [fake].
  ///
  /// ```dart
  /// await SmsCapability.send(to: '+33 6 12 34 56 78', text: 'Your code is 123456');
  /// ```
  @internal
  static Future<void> send({required String to, required String text}) async {
    final number = normalizePhone(to);
    if (number == null) {
      throw ArgumentError.value(maskPhone(to), 'to', 'must be in form E.164');
    }
    final message = SmsMessage(to: number, text: text);
    final outbox = _state.outbox;
    if (outbox != null) return outbox.recordCode(message);
    await push(message);
  }

  /// Puts [message] in [queue], sealed, and returns once it waits there.
  ///
  /// `SmsClient.send` and [send] call it once they wrote the message.
  /// Throws a [BindingError] when the SMS are not open.
  @internal
  static Future<void> push(SmsMessage message) async {
    if (_state.sender == null) throw BindingError('sms', 'SmsCapability.open');
    await queue.push(message);
  }

  /// Hands [message] to the provider now.
  ///
  /// The handler of [queue] calls it; a route never should. A number
  /// outside the prefixes of a staging server is held back and logged, a
  /// message already marked as sent is not sent again, a refusal for good
  /// is logged and dropped, and a provider that cannot take it now, or
  /// does not answer within [limit], throws its [CloudUnavailable], so
  /// that the queue tries it again. A cache store that cannot read or
  /// write the mark is logged and sends rather than loses: a code sent
  /// twice is better than a code lost. Throws a [BindingError] before
  /// [open].
  @internal
  static Future<void> deliver(SmsMessage message) async {
    final sender =
        _state.sender ?? (throw BindingError('sms', 'SmsCapability.open'));
    final fields = {
      'id': message.id,
      'template': ?message.template,
      'to': maskPhone(message.to),
    };
    final allowed = _state.allowed;
    if (allowed != null && !allowed.any(message.to.startsWith)) {
      _log.info('held back, outside SMS_ALLOW', fields: fields);
      return;
    }
    if (await _wasSent(message, fields)) return;
    try {
      await sender
          .send(message)
          .timeout(
            _state.limit,
            onTimeout: () =>
                throw const CloudTimeout('the provider did not answer in time'),
          );
      _log.info('sent', fields: fields);
    } on CloudRefusal catch (refusal) {
      _log.warning(
        'refused',
        fields: {
          ...fields,
          'status': refusal.status,
          'reason': _masked(refusal.message),
        },
      );
    } on CloudUnavailable catch (failure) {
      _log.warning(
        'not sent, tried again',
        fields: {
          ...fields,
          'reason': _masked(failure.message),
        },
      );
      rethrow;
    }
    await _markSent(message, fields);
  }

  /// Whether the mark of [message] says the provider already took it,
  /// which is logged with [fields]; false when the store cannot answer.
  static Future<bool> _wasSent(
    SmsMessage message,
    Map<String, Object?> fields,
  ) async {
    try {
      if (await CacheStore.current.get(_sentKey(message)) == null) {
        return false;
      }
    } on Exception catch (error) {
      _log.warning(
        'sent marker not read, the message is sent',
        fields: {...fields, 'reason': '$error'},
      );
      return false;
    }
    _log.info('already sent, not sent again', fields: fields);
    return true;
  }

  /// Marks [message] as taken by the provider, and logs with [fields]
  /// rather than throws when the store fails: throwing would make the
  /// queue send it a second time.
  static Future<void> _markSent(
    SmsMessage message,
    Map<String, Object?> fields,
  ) async {
    try {
      await CacheStore.current.set(_sentKey(message), '1', sentLifetime);
    } on Exception catch (error) {
      _log.warning(
        'sent marker not written, a retry may send the message again',
        fields: {...fields, 'reason': '$error'},
      );
    }
  }

  /// The key of the mark of [message].
  static String _sentKey(SmsMessage message) => 'sms:sent:${message.id}';

  /// [reason], the answer of a provider, with every number in it masked,
  /// since a provider sometimes repeats the number it refused.
  static String _masked(String reason) => reason.replaceAllMapped(
    RegExp(r'\+?\d{7,15}'),
    (match) => maskPhone(match[0]!),
  );

  /// Whether a message sent now goes somewhere: the SMS are open, or a
  /// test called [fake].
  ///
  /// `auth` reads it before it writes a code that only an SMS can carry.
  @internal
  static bool get sends => _state.sender != null || _state.outbox != null;

  /// Catches every message sent from now on in an [SmsOutbox], instead of
  /// the queue, until [reset].
  ///
  /// ```dart
  /// final outbox = SmsCapability.fake();
  /// await Sms.loginAlert.send(account);
  /// outbox.sent(Sms.loginAlert).single.to; // +33612345678
  /// ```
  @visibleForTesting
  static SmsOutbox fake() => _state.outbox = SmsOutbox();

  /// Closes the connections of the provider; nothing before [open].
  ///
  /// `closeOnSignal` calls it once the queues stopped, since their last
  /// jobs may still send a message.
  static void close() => _state.sender?.close();

  /// Forgets the provider, its wait, the seal, the prefixes and the outbox
  /// of [fake], for tests.
  @visibleForTesting
  static void reset() {
    _state.sender?.close();
    _state = _SmsState();
  }
}

/// What [SmsCapability] holds between calls: the provider, its wait, the
/// seal, the prefixes and the outbox of [SmsCapability.fake].
final class _SmsState {
  /// The sender [SmsCapability.open] built, null before it.
  SmsSender? sender;

  /// The longest [SmsCapability.deliver] waits for the provider, the wait
  /// [SmsCapability.openWith] was given.
  Duration limit = SmsCapability.limit;

  /// The prefixes of the numbers a staging server may text, or null for
  /// every number.
  List<String>? allowed;

  /// The outbox of [SmsCapability.fake], which catches the messages instead of
  /// the queue, null outside tests.
  SmsOutbox? outbox;

  /// The seal [SmsCapability.open] or [SmsCapability.openWith] chose, null
  /// before them.
  JobSeal? seal;
}
