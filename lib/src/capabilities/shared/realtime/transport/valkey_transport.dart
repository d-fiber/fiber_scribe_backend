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
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/types/errors/refusal.dart';

/// The transport through Valkey: `PUBLISH` through the pool of a
/// [ValkeyClient], and one [ValkeySubscriber] on the pattern of every
/// realtime channel, to the same server.
///
/// Valkey lets a connection in subscribed mode send nothing else, so the
/// subscription takes one connection of its own while publishing shares
/// the pool. Each instance subscribes to
/// `<prefix>scribe:realtime:<database>:*` once and the bus picks out the
/// topics its clients follow. A subscription that breaks is opened again by
/// the subscriber, and the listener hears a gap.
///
/// Valkey carries a published message to every subscriber of the server,
/// whatever database each connection selected, so the channel starts with
/// the `prefix` of [ValkeyClient.url] and names its database: two projects,
/// or the staging and the production of one, that share a server, on two
/// databases or on one database with two prefixes as their keys do, never
/// receive each other's events. A cluster has only database 0, so there
/// the prefix alone keeps them apart.
///
/// `RealtimeBus.over` builds one.
///
/// ```dart
/// final transport = ValkeyTransport(Valkey.client, listener);
/// await transport.ready;
/// ```
@internal
final class ValkeyTransport implements RealtimeTransport {
  /// The transport through [_client] that tells [_listener], which starts
  /// subscribing at once.
  ValkeyTransport(this._client, this._listener)
    : _prefix =
          '${_client.url.prefix}scribe:realtime:${_client.url.database}:' {
    _subscriber = ValkeySubscriber(
      _client.url,
      '$_prefix*',
      _received,
      onResubscribed: _listener.onGap,
    );
  }

  /// The start of every channel, `<prefix>scribe:realtime:<database>:`,
  /// which keeps scribe's events apart from what else the server carries,
  /// and the events of one prefix or one database apart from those of
  /// another.
  final String _prefix;

  /// The pool `PUBLISH` goes through.
  final ValkeyClient _client;

  /// What hears each event and each gap.
  final TransportListener _listener;

  /// The subscription to every realtime channel, which reconnects by
  /// itself.
  late final ValkeySubscriber _subscriber;

  @override
  Future<void> get ready => _subscriber.ready;

  /// Throws a [Refusal.unavailable] when Valkey does not take the event,
  /// which a route answers with a 503.
  @override
  Future<void> publish(String topicId, String payload) async {
    try {
      await _client.command(['PUBLISH', '$_prefix$topicId', payload]);
    } on ValkeyException catch (error) {
      throw Refusal.unavailable('Valkey did not take the event: $error');
    }
  }

  /// The script that keeps an event in the stream of its family and
  /// publishes it with its place, in one step: `KEYS[1]` the stream,
  /// `ARGV` the bound, the topic, the payload and the channel.
  ///
  /// Run by `EVAL`, the two cannot part: no instance receives an event a
  /// replay would not find, nor does a replay find one nobody received.
  static const String _publishKept = '''
local id = redis.call('XADD', KEYS[1], 'MAXLEN', '~', ARGV[1], '*', 't', ARGV[2], 'd', ARGV[3])
redis.call('PUBLISH', ARGV[4], id .. ' ' .. ARGV[3])
return id''';

  /// The stream where [family] keeps its events,
  /// `<prefix>scribe:realtime:<database>:kept:<family>`.
  String _stream(String family) => '${_prefix}kept:$family';

  /// The channel of a kept event of [topicId], a `~` before the topic: no
  /// topic starts with one, so a kept event never reads as another.
  String _keptChannel(String topicId) => '$_prefix~$topicId';

  /// Throws a [Refusal.unavailable] when Valkey does not take the event.
  @override
  Future<String> publishKept(
    String topicId,
    String payload, {
    required String family,
    required int keep,
  }) async {
    try {
      final id = await _client.command([
        'EVAL',
        _publishKept,
        1,
        _stream(family),
        keep,
        topicId,
        payload,
        _keptChannel(topicId),
      ]);
      if (id is String && RealtimeEvent.isId(id)) return id;
      throw Refusal.unavailable('Valkey kept the event under $id.');
    } on ValkeyException catch (error) {
      throw Refusal.unavailable('Valkey did not take the event: $error');
    }
  }

  @override
  Future<KeptEvents> keptAfter(
    String family,
    String after, {
    required int limit,
  }) async {
    final List<Object?> replies;
    try {
      replies = await _client.pipeline([
        ['XINFO', 'STREAM', _stream(family)],
        ['XRANGE', _stream(family), '($after', '+', 'COUNT', limit + 1],
      ]);
    } on ValkeyCommandFailure {
      return (events: const <RealtimeEvent>[], complete: false);
    }
    if (replies case [final List<Object?> info, final List<Object?> entries]) {
      final dropped = _field(info, 'max-deleted-entry-id');
      if (dropped is String && RealtimeEvent.compareIds(after, dropped) < 0) {
        return (events: const <RealtimeEvent>[], complete: false);
      }
      final events = <RealtimeEvent>[];
      for (final entry in entries) {
        if (entry case [
          final String id,
          final List<Object?> fields,
        ] when events.length < limit) {
          final topicId = _field(fields, 't');
          final data = _field(fields, 'd');
          if (topicId is! String || data is! String) {
            return (events: events, complete: false);
          }
          events.add(RealtimeEvent(topicId, data, id: id));
        } else {
          return (events: events, complete: false);
        }
      }
      return (events: events, complete: true);
    }
    return (events: const <RealtimeEvent>[], complete: false);
  }

  @override
  Future<void> markGap(String family, {required int keep}) async {
    try {
      await _client.command([
        'XADD',
        _stream(family),
        'MAXLEN',
        '~',
        keep,
        '*',
        'g',
        '1',
      ]);
    } on ValkeyException catch (error) {
      throw Refusal.unavailable('Valkey did not mark the gap: $error');
    }
  }

  /// The hash of the presences held on [topicId],
  /// `<prefix>scribe:realtime:<database>:presence:<topic>`.
  String _presenceKey(String topicId) => '${_prefix}presence:$topicId';

  /// Throws a [Refusal.unavailable] when Valkey does not take the change.
  @override
  Future<void> publishPresence(String topicId, String payload) async {
    try {
      await _client.command(['PUBLISH', '$_prefix@$topicId', payload]);
    } on ValkeyException catch (error) {
      throw Refusal.unavailable('Valkey did not take the presence: $error');
    }
  }

  @override
  Future<Map<String, String>> presenceOn(String topicId) async {
    final reply = await _client.command(['HGETALL', _presenceKey(topicId)]);
    final pairs = switch (reply) {
      final List<Object?> list => list,
      final Map<Object?, Object?> map => [
        for (final MapEntry(:key, :value) in map.entries) ...[key, value],
      ],
      _ => const <Object?>[],
    };
    return {
      for (var index = 0; index + 1 < pairs.length; index += 2)
        if (pairs[index] case final String ref)
          if (pairs[index + 1] case final String value) ref: value,
    };
  }

  @override
  Future<void> holdPresence(
    String topicId,
    Map<String, String> entries, {
    required Duration keep,
  }) async {
    if (entries.isEmpty) return;
    final key = _presenceKey(topicId);
    await _client.pipeline([
      [
        'HSET',
        key,
        for (final MapEntry(key: ref, :value) in entries.entries) ...[
          ref,
          value,
        ],
      ],
      ['PEXPIRE', key, keep.inMilliseconds],
    ]);
  }

  @override
  Future<bool> dropPresence(String topicId, String ref) async =>
      await _client.command(['HDEL', _presenceKey(topicId), ref]) == 1;

  @override
  Future<void> close() => _subscriber.close();

  /// Hands a message of [channel] to the listener, without its prefix,
  /// with its place for a kept event; drops a kept event whose place is
  /// not one Valkey writes, which only whoever can publish could send.
  void _received(String channel, String payload) {
    if (!channel.startsWith(_prefix)) return;
    final topicId = channel.substring(_prefix.length);
    if (topicId.startsWith('@')) {
      _listener.onPresence(topicId.substring(1), payload);
      return;
    }
    if (!topicId.startsWith('~')) {
      _listener.onMessage(topicId, payload, null);
      return;
    }
    final space = payload.indexOf(' ');
    if (space < 0) return;
    final id = payload.substring(0, space);
    if (!RealtimeEvent.isId(id)) return;
    _listener.onMessage(topicId.substring(1), payload.substring(space + 1), id);
  }

  /// The value of the field [name] in [pairs], a flat list of names and
  /// values as Valkey answers a stream entry or `XINFO`, or null.
  static Object? _field(List<Object?> pairs, String name) {
    for (var index = 0; index + 1 < pairs.length; index += 2) {
      if (pairs[index] == name) return pairs[index + 1];
    }
    return null;
  }
}
