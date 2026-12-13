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

import 'package:engine/services.dart' show ValkeyRealtime;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/types/errors/refusal.dart';

/// The transport through Valkey: each step one call of the services of
/// `package:engine` ([ValkeyRealtime]) through the pool of a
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
/// the prefix alone keeps them apart. The services name the channels, the
/// streams and the hashes the same for every binding, so every instance of
/// the fleet hears and replays what this one publishes.
///
/// `RealtimeBus.over` builds one.
///
/// ```dart
/// final transport = ValkeyTransport(Valkey.client, listener);
/// await transport.ready;
/// ```
@internal
final class ValkeyTransport implements RealtimeTransport {
  /// The transport through [client] that tells [_listener], which starts
  /// subscribing at once.
  ValkeyTransport(ValkeyClient client, this._listener)
    : _realtime = ValkeyRealtime(client) {
    _subscriber = ValkeySubscriber(
      client.url,
      _realtime.pattern,
      _received,
      onResubscribed: _listener.onGap,
    );
  }

  /// The channels, streams and hashes of the bus in Valkey.
  final ValkeyRealtime _realtime;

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
  Future<void> publish(String topicId, String payload) =>
      _taking('the event', _realtime.publish(topicId, payload));

  /// Throws a [Refusal.unavailable] when Valkey does not take the event.
  ///
  /// Keeping and publishing run as one script, so no instance receives an
  /// event a replay would not find, nor does a replay find one nobody
  /// received.
  @override
  Future<String> publishKept(
    String topicId,
    String payload, {
    required String family,
    required int keep,
  }) => _taking(
    'the event',
    _realtime.publishKept(topicId, payload, family: family, keep: keep),
  );

  @override
  Future<KeptEvents> keptAfter(
    String family,
    String after, {
    required int limit,
  }) async {
    final replay = await _realtime.keptAfter(family, after, limit: limit);
    return (
      events: [
        for (final (:id, :topic, :data) in replay.events)
          RealtimeEvent(topic, data, id: id),
      ],
      complete: replay.complete,
    );
  }

  /// Throws a [Refusal.unavailable] when Valkey does not mark the gap.
  @override
  Future<void> markGap(String family, {required int keep}) =>
      _taking('the gap', _realtime.markGap(family, keep: keep));

  /// Throws a [Refusal.unavailable] when Valkey does not take the change.
  @override
  Future<void> publishPresence(String topicId, String payload) =>
      _taking('the presence', _realtime.publishPresence(topicId, payload));

  @override
  Future<Map<String, String>> presenceOn(String topicId) =>
      _realtime.presenceOn(topicId);

  @override
  Future<void> holdPresence(
    String topicId,
    Map<String, String> entries, {
    required Duration keep,
  }) => _realtime.holdPresence(topicId, entries, keep: keep);

  @override
  Future<bool> dropPresence(String topicId, String ref) =>
      _realtime.dropPresence(topicId, ref);

  @override
  Future<void> close() => _subscriber.close();

  /// What [step] gives, or a [Refusal.unavailable] naming [what] when
  /// Valkey does not take it, which a route answers with a 503.
  static Future<T> _taking<T>(String what, Future<T> step) async {
    try {
      return await step;
    } on ValkeyException catch (error) {
      throw Refusal.unavailable('Valkey did not take $what: $error');
    }
  }

  /// Hands a message of [channel] to the listener, without its prefix,
  /// with its place for a kept event; drops what the services do not read
  /// as a message of the bus, such as a kept event whose place is not one
  /// Valkey writes, which only whoever can publish could send.
  void _received(String channel, String payload) {
    switch (_realtime.read(channel, payload)) {
      case null:
        return;
      case (:final topic, :final payload, presence: true, id: _):
        _listener.onPresence(topic, payload);
      case (:final topic, :final payload, :final id, presence: false):
        _listener.onMessage(topic, payload, id);
    }
  }
}
