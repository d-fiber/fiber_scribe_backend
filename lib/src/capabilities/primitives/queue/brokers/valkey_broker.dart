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

import 'dart:io';

import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The logger of the package, for the warning on stream entries without a
/// body.
const Logger _log = Logger('queue');

/// A broker on Valkey Streams, for the VPS.
///
/// The VPS already runs Valkey for the cache, and its streams carry
/// what the package needs from a broker: acknowledgement, claiming a
/// message whose holder died, and a delivery counter. A dedicated broker
/// would be one more container to run and back up.
///
/// Each queue is a stream, `<prefix>q:<name>` (`QueueKeys.stream`), read by
/// one consumer group, `workers`. A message read and not acknowledged stays
/// pending in the group; once it has been pending longer than its
/// visibility, the next receiver claims it, and the group's own delivery
/// counter gives [ReceivedMessage.redeliveries]. An acknowledged message is
/// removed from the stream, so the stream holds what is waiting or in
/// flight, and nothing else.
///
/// A read that waits for messages holds its connection until it returns,
/// so each queue reads on a connection of its own, and publishing,
/// acknowledging and claiming share a small pool. A read asked not to wait
/// sends no `BLOCK` at all: `BLOCK 0` would mean waiting forever.
///
/// The visibility is the reader's: a message is claimed by whoever reads
/// with a visibility shorter than the time it has been pending.
///
/// A Valkey that restarts without persistence, fails over to a replica that
/// had not received the group yet, or is flushed loses the group with the
/// stream, and every read then fails with `NOGROUP`. A read that meets it
/// declares the queue again, which creates the stream and the group, and
/// reads once more, so that the queue goes on without a restart of the
/// server; what the stream held is lost with it, while the jobs of the
/// outbox and the delayed jobs, which live in Postgres, are not.
///
/// An entry without a `body` field, which only another writer of the stream
/// can leave, is acknowledged and deleted as soon as it is read, and logged:
/// left pending, it would be claimed again on every receive for ever. An
/// entry deleted while pending needs nothing of the kind, since claiming it
/// removes it from the group.
///
/// `QueueCapability.open` builds it from a `valkey://` address.
///
/// ```dart
/// final broker = ValkeyBroker(ValkeyUrl.parse('valkey://:secret@queue:6379'));
/// await QueueCapability.openWith(broker, queues: [welcomeEmails]);
/// ```
final class ValkeyBroker implements Broker {
  /// A broker on the Valkey at [url], whose streams start with [prefix], the
  /// `prefix` of `QUEUE_URL`.
  ValkeyBroker(ValkeyUrl url, {String prefix = ''})
    : _keys = QueueKeys(prefix),
      _url = url,
      _client = ValkeyClient(url),
      _consumer = '${Platform.localHostname}-$pid-${Identifier.next()}';

  /// The consumer group every instance reads in.
  static const String group = 'workers';

  /// The number of entries a dead-letter stream keeps, the oldest dropped
  /// first.
  ///
  /// Valkey keeps everything in memory, and a defect that buries every job
  /// would otherwise fill it. Each buried job is also logged.
  static const int deadLetterCap = 10000;

  /// The address of Valkey, from which each reader opens its own
  /// connection.
  final ValkeyUrl _url;

  /// The pool that publishes, acknowledges, claims and counts.
  final ValkeyClient _client;

  /// The connection each queue reads on, opened at its first read, so that
  /// a waiting read holds nothing else up.
  final Map<String, ValkeyClient> _readers = {};

  /// The name of this instance in the group: host, process and a unique
  /// identifier, so that two processes on one host never share pending
  /// messages.
  final String _consumer;

  /// The names of the streams, with the prefix of `QUEUE_URL`.
  final QueueKeys _keys;

  /// The stream of [queue].
  String _key(String queue) => _keys.stream(queue);

  @override
  Future<void> declare(String queue) async {
    try {
      await _client.command([
        'XGROUP',
        'CREATE',
        _key(queue),
        group,
        '0',
        'MKSTREAM',
      ]);
    } on ValkeyCommandFailure catch (failure) {
      if (!failure.message.startsWith('BUSYGROUP')) rethrow;
    }
  }

  @override
  Future<void> publish(String queue, String body) async {
    await _client.command([
      'XADD',
      _key(queue),
      if (QueueName.trusted(queue).isDead) ...['MAXLEN', '~', deadLetterCap],
      '*',
      'body',
      body,
    ]);
  }

  /// Declares [queue] again and reads once more when the group is gone,
  /// as the class says.
  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async {
    try {
      return await _receive(queue, max, visibility, wait);
    } on ValkeyCommandFailure catch (failure) {
      if (!failure.message.startsWith('NOGROUP')) rethrow;
      _log.warning(
        'consumer group lost, created again',
        fields: {'queue': queue},
      );
      await declare(queue);
      return _receive(queue, max, visibility, wait);
    }
  }

  /// Up to [max] messages of [queue], those pending longer than
  /// [visibility] first, then new ones, waiting up to [wait] for a first
  /// one.
  Future<List<ReceivedMessage>> _receive(
    String queue,
    int max,
    Duration visibility,
    Duration wait,
  ) async {
    final claimed = await _claim(queue, max, visibility);
    if (claimed.length >= max) return claimed;
    final reader = _readers[queue] ??= ValkeyClient(
      _url.dedicated(wait + const Duration(seconds: 5)),
    );
    final reply = await reader.command([
      'XREADGROUP',
      'GROUP',
      group,
      _consumer,
      'COUNT',
      max - claimed.length,
      if (claimed.isEmpty && wait > Duration.zero) ...[
        'BLOCK',
        wait.inMilliseconds,
      ],
      'STREAMS',
      _key(queue),
      '>',
    ]);
    if (reply is! List<Object?> || reply.isEmpty) return claimed;
    final entries = (reply.first! as List<Object?>)[1]! as List<Object?>;
    final read = await _messages(
      queue,
      entries.cast<List<Object?>>(),
      (_) => 0,
    );
    return [...claimed, ...read];
  }

  /// Claims the messages pending in [queue] for longer than [visibility],
  /// whose holder died or ran out of time.
  ///
  /// Only one receiver gets each: a claim resets the idle time, and the
  /// second claim asks for a minimum idle time the message no longer has.
  /// Valkey leaves out of the reply, and out of the group, an entry deleted
  /// while pending; an entry without a body is dropped by [_drop].
  Future<List<ReceivedMessage>> _claim(
    String queue,
    int max,
    Duration visibility,
  ) async {
    final pending =
        await _client.command([
              'XPENDING',
              _key(queue),
              group,
              'IDLE',
              visibility.inMilliseconds,
              '-',
              '+',
              max,
            ])
            as List<Object?>? ??
        const [];
    if (pending.isEmpty) return const [];
    final counts = {
      for (final item in pending.cast<List<Object?>>())
        item[0]! as String: item[3]! as int,
    };
    final entries =
        await _client.command([
              'XCLAIM',
              _key(queue),
              group,
              _consumer,
              visibility.inMilliseconds,
              ...counts.keys,
            ])
            as List<Object?>? ??
        const [];
    return _messages(
      queue,
      entries.whereType<List<Object?>>(),
      (id) => counts[id]!,
    );
  }

  /// The messages of the stream [entries] of [queue] that carry a body, each
  /// counted as [redeliveries] answers for its identifier; the entries
  /// without one are dropped by [_drop].
  Future<List<ReceivedMessage>> _messages(
    String queue,
    Iterable<List<Object?>> entries,
    int Function(String id) redeliveries,
  ) async {
    final messages = <ReceivedMessage>[];
    final bodiless = <String>[];
    for (final entry in entries) {
      final id = entry[0]! as String;
      if (_body(entry) case final body?) {
        messages.add(
          ReceivedMessage(
            body: body,
            redeliveries: redeliveries(id),
            receipt: id,
          ),
        );
      } else {
        bodiless.add(id);
      }
    }
    await _drop(queue, bodiless);
    return messages;
  }

  /// Acknowledges and deletes the entries [ids] of [queue], read without a
  /// `body` field, and logs how many there were.
  ///
  /// No handler can run such an entry, and a pending one would be claimed
  /// again on every receive. Does nothing when [ids] is empty.
  Future<void> _drop(String queue, List<String> ids) async {
    if (ids.isEmpty) return;
    _log.warning(
      'stream entries without a body, dropped',
      fields: {'queue': queue, 'count': ids.length},
    );
    await _client.pipeline([
      ['XACK', _key(queue), group, ...ids],
      ['XDEL', _key(queue), ...ids],
    ]);
  }

  /// The `body` field of a stream [entry], or `null` when it has none.
  static String? _body(List<Object?> entry) {
    final fields = entry[1];
    if (fields is! List<Object?>) return null;
    for (var index = 0; index + 1 < fields.length; index += 2) {
      if (fields[index] == 'body') return fields[index + 1] as String?;
    }
    return null;
  }

  /// Claims [message] again for this consumer, which sets its idle time
  /// back to zero.
  ///
  /// `JUSTID` keeps the delivery counter of the group where it is, so an
  /// extension is not read as a redelivery; the [visibility] itself lives
  /// with the readers, which claim what has been idle longer than theirs.
  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) async {
    await _client.command([
      'XCLAIM',
      _key(queue),
      group,
      _consumer,
      0,
      message.receipt,
      'JUSTID',
    ]);
  }

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) async {
    final id = message.receipt as String;
    await _client.pipeline([
      ['XACK', _key(queue), group, id],
      ['XDEL', _key(queue), id],
    ]);
  }

  @override
  Future<int?> waiting(String queue) async =>
      await _client.command(['XLEN', _key(queue)]) as int?;

  @override
  Future<void> close() async {
    await Future.wait([
      _client.close(),
      for (final reader in _readers.values) reader.close(),
    ]);
    _readers.clear();
  }
}
