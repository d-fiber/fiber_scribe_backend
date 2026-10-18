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

import 'dart:async';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';

/// The transport of a single process: an event goes straight back to it,
/// in a later microtask, as it would come back from Valkey, and the events
/// a family keeps stay in its memory, as a stream of Valkey keeps them.
///
/// `RealtimeBus.memory` builds one for a test that runs without Valkey.
///
/// ```dart
/// final transport = MemoryTransport(listener);
/// await transport.publish('todos', '{}'); // the listener hears it next
/// ```
@internal
final class MemoryTransport implements RealtimeTransport {
  /// A transport that hands every event to [_listener].
  MemoryTransport(this._listener);

  /// What hears each event.
  final TransportListener _listener;

  @override
  Future<void> get ready => Future.value();

  /// The events each family keeps, oldest first; a gap is an entry
  /// without a topic.
  final Map<String, List<RealtimeEvent?>> _kept = {};

  /// The places of [_kept], in the order of its entries.
  final Map<String, List<String>> _places = {};

  /// Whether each family dropped an event to keep at most its bound.
  final Map<String, String> _dropped = {};

  /// The millisecond of the last place given, and the rank in it.
  int _lastMillisecond = 0;

  /// The rank of the last place in [_lastMillisecond].
  int _rank = 0;

  @override
  Future<void> publish(String topicId, String payload) async {
    scheduleMicrotask(() => _listener.onMessage(topicId, payload, null));
  }

  @override
  Future<String> publishKept(
    String topicId,
    String payload, {
    required String family,
    required int keep,
  }) async {
    final id = _keep(family, RealtimeEvent(topicId, payload), keep);
    scheduleMicrotask(() => _listener.onMessage(topicId, payload, id));
    return id;
  }

  @override
  Future<KeptEvents> keptAfter(
    String family,
    String after, {
    required int limit,
  }) async {
    final places = _places[family];
    final dropped = _dropped[family];
    if (places == null ||
        (dropped != null && RealtimeEvent.compareIds(after, dropped) < 0)) {
      return (events: const <RealtimeEvent>[], complete: false);
    }
    final kept = _kept[family]!;
    final events = <RealtimeEvent>[];
    for (final (index, id) in places.indexed) {
      if (RealtimeEvent.compareIds(id, after) <= 0) continue;
      final event = kept[index];
      if (event == null || events.length == limit) {
        return (events: events, complete: false);
      }
      events.add(RealtimeEvent(event.topicId, event.data, id: id));
    }
    return (events: events, complete: true);
  }

  @override
  Future<void> markGap(String family, {required int keep}) async {
    _keep(family, null, keep);
  }

  /// The presences held on each topic, by the reference of their socket.
  final Map<String, Map<String, String>> _presence = {};

  @override
  Future<void> publishPresence(String topicId, String payload) async {
    scheduleMicrotask(() => _listener.onPresence(topicId, payload));
  }

  @override
  Future<Map<String, String>> presenceOn(String topicId) async =>
      Map.of(_presence[topicId] ?? const {});

  @override
  Future<void> holdPresence(
    String topicId,
    Map<String, String> entries, {
    required Duration keep,
  }) async {
    _presence.putIfAbsent(topicId, () => {}).addAll(entries);
  }

  @override
  Future<bool> dropPresence(String topicId, String ref) async {
    final held = _presence[topicId];
    final dropped = held?.remove(ref) != null;
    if (held != null && held.isEmpty) _presence.remove(topicId);
    return dropped;
  }

  /// Keeps [event], or a gap when null, among the last [keep] of [family],
  /// and answers its place.
  String _keep(String family, RealtimeEvent? event, int keep) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now > _lastMillisecond) {
      _lastMillisecond = now;
      _rank = 0;
    } else {
      _rank++;
    }
    final id = '$_lastMillisecond-$_rank';
    final kept = _kept.putIfAbsent(family, () => []);
    final places = _places.putIfAbsent(family, () => []);
    kept.add(event);
    places.add(id);
    while (kept.length > keep) {
      kept.removeAt(0);
      _dropped[family] = places.removeAt(0);
    }
    return id;
  }

  @override
  Future<void> close() async {}
}
