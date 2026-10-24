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

/// The bus that carries realtime events from where they are published to
/// the clients that follow their topic, under every `RealtimeClient`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/presence_board.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/memory_transport.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/valkey_transport.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/scope/caller.dart';

/// The logger of the bus, whose lines carry the scope `realtime`.
const Logger _log = Logger('realtime');

/// How a socket shows the [event] of its [topic] to its [caller]: the event
/// it sends, or null to send nothing.
///
/// [topic] is the one the socket follows, which may carry a condition of
/// its own; the event on the bus is the same for every socket, and the view
/// tells each what its caller may read of it.
typedef TopicView =
    Future<RealtimeEvent?> Function(
      RealtimeEvent event,
      Caller caller,
      Topic topic,
    );

/// The one connection of a process to the realtime events of every
/// instance, which each `RealtimeClient` family publishes through.
///
/// A project never builds one: [current] is built at its first use over
/// the `Valkey.client` the generated server opened, so publishing opens no
/// new pool. Only its subscription takes one connection of its own, since
/// Valkey lets a connection in subscribed mode send nothing else; each
/// instance holds one subscription to the pattern
/// `<prefix>scribe:realtime:<database>:*`, the `prefix` and the database of
/// `VALKEY_URL`, and picks out the topics its own clients follow. Events
/// are not stored: a client receives what is published while it is
/// connected, and reads the current state with an ordinary route when it
/// connects. A test sets
/// [current] to [RealtimeBus.memory], which keeps events in the process.
///
/// ```dart
/// RealtimeBus.current = RealtimeBus.memory(); // in a test
/// ```
final class RealtimeBus {
  /// The bus that sends through the transport [connect] builds, which
  /// tells this bus each event, each change of presence and each gap.
  RealtimeBus._(RealtimeTransport Function(TransportListener) connect) {
    _transport = connect((
      onMessage: _deliver,
      onPresence: (topicId, payload) => presence.received(topicId, payload),
      onGap: _endListeners,
    ));
    presence = PresenceBoard(_transport);
  }

  /// A bus that keeps events in this process.
  factory RealtimeBus.memory() => RealtimeBus._(MemoryTransport.new);

  /// A bus that publishes through [client] and subscribes on a connection
  /// of its own to the same Valkey.
  ///
  /// It starts subscribing at once; [ready] says when it is in place. A
  /// subscription that breaks is opened again, waiting from 100
  /// milliseconds up to 5 seconds between tries; the events published
  /// meanwhile are lost for the clients of this instance. [close] closes
  /// the subscription, not [client], which belongs to whoever opened it.
  factory RealtimeBus.over(ValkeyClient client) =>
      RealtimeBus._((listener) => ValkeyTransport(client, listener));

  /// A bus over the transport [connect] builds, for a test that makes a
  /// transport fail on purpose.
  @visibleForTesting
  factory RealtimeBus.through(
    RealtimeTransport Function(TransportListener listener) connect,
  ) => RealtimeBus._(connect);

  /// The bus of this process, built at its first use over the
  /// `Valkey.client` the generated server opened, unless a test set
  /// another one.
  ///
  /// Reading it first throws a [StateError] when Valkey is not open, which
  /// only happens in a server built by hand.
  // ignore: prefer_constructors_over_static_methods
  static RealtimeBus get current =>
      _current ??= RealtimeBus.over(Valkey.client);

  static set current(RealtimeBus bus) => _current = bus;

  /// The bus [current] answers, null until its first use.
  static RealtimeBus? _current;

  /// The presences the sockets of this instance hold, and the changes of
  /// who is on each topic.
  @internal
  late final PresenceBoard presence;

  /// Closes the bus of this process when one was built, which ends every
  /// stream and closes the sockets of `Subscription` routes with 4503; does
  /// nothing when none was, without building one.
  static Future<void> closeCurrent() async {
    final bus = _current;
    _current = null;
    await bus?.close();
  }

  /// Completes once events from the other instances arrive; at once for a
  /// bus in memory.
  ///
  /// A `Subscription` route waits for it before it opens a WebSocket, so an
  /// event published right after the client connects is not lost. Throws
  /// a [Refusal.unavailable] when the first subscription fails, which the
  /// route answers with a 503.
  Future<void> get ready async {
    try {
      await _transport.ready;
    } on Object catch (error) {
      throw Refusal.unavailable(
        'Valkey did not accept the subscription: $error',
      );
    }
  }

  /// The largest event, once encoded, 64 KiB: a realtime event says what
  /// changed, and the client reads anything larger from a route.
  static const maxEventBytes = 64 * 1024;

  /// The connection to the other instances.
  late final RealtimeTransport _transport;

  /// The streams of the clients of this instance, by the topic they
  /// follow.
  final _listeners = <String, Set<StreamController<RealtimeEvent>>>{};

  /// How many topics the clients of this instance follow, for the tests
  /// that check a client which left stopped following.
  @visibleForTesting
  int get followedTopics => _listeners.length;

  /// Sends [data], encoded as JSON, to every client following [topic].
  ///
  /// It completes once the event left this instance, not once clients
  /// received it.
  ///
  /// Throws an [ArgumentError] when the encoded event is over
  /// [maxEventBytes], and a [Refusal.unavailable] when Valkey cannot take
  /// it, which a route answers with a 503.
  ///
  /// ```dart
  /// await bus.publish(Topic('todo', '7'), {'id': 7, 'done': true});
  /// ```
  Future<void> publish(Topic topic, Object? data) =>
      publishEncoded(topic, jsonEncode(data));

  /// Sends [payload], a JSON text, to every client following [topic], as
  /// [publish] does, for a caller that sends the same event on several
  /// topics and encodes it once.
  ///
  /// Throws an [ArgumentError] when [payload] is over [maxEventBytes], and
  /// a [Refusal.unavailable] when Valkey cannot take it.
  ///
  /// ```dart
  /// await bus.publishEncoded(Topic('todos'), '{"done":true}');
  /// ```
  @internal
  Future<void> publishEncoded(Topic topic, String payload) {
    if (utf8.encode(payload).length > maxEventBytes) {
      throw ArgumentError.value(
        topic.id,
        'data',
        'The event is over $maxEventBytes bytes once encoded',
      );
    }
    if (_keeps.containsKey(topic.name)) {
      return _transport.publishKept(
        topic.id,
        payload,
        family: topic.name,
        keep: maxKept,
      );
    }
    return _transport.publish(topic.id, payload);
  }

  /// How long each family keeps its events for a replay, by name, for the
  /// families that keep them.
  static final Map<String, Duration> _keeps = {};

  /// The most events one family keeps, ten thousand: past it, the oldest
  /// go first, and a replay from before them tells its client to read the
  /// state again.
  static const int maxKept = 10000;

  /// The most events one replay hands a socket, a thousand: a client
  /// further behind reads the state again, which costs less than catching
  /// up event by event.
  static const int replayLimit = 1000;

  /// Makes the family [name] keep its events [keep] long, at most
  /// [maxKept], so that a client that connects again receives those it
  /// missed.
  ///
  /// A `RealtimeClient` declared with `replay` registers its family, and
  /// the realtime of a table declared with `replay:` its own.
  @internal
  static void keepFor(String name, Duration keep) => _keeps[name] = keep;

  /// How long the family [name] keeps its events, or null when it keeps
  /// none.
  @internal
  static Duration? keptFor(String name) => _keeps[name];

  /// The events [family] kept after [after], the place of the last event
  /// a client received, and whether they are every event it missed.
  ///
  /// They are not when the family keeps no event, when [after] is older
  /// than what the family keeps, by its time or its count, when a gap was
  /// marked since, when more than [replayLimit] wait, and when Valkey does
  /// not answer: the client then reads the state again. A place whose
  /// millisecond does not fit in 64 bits, which a client forged since no
  /// stream writes one, is missed too.
  Future<KeptEvents> replay(String family, String after) async {
    const missed = (events: <RealtimeEvent>[], complete: false);
    final keep = _keeps[family];
    if (keep == null || !RealtimeEvent.isId(after)) return missed;
    final kept = int.tryParse(after.split('-').first);
    if (kept == null ||
        DateTime.now().millisecondsSinceEpoch - kept > keep.inMilliseconds) {
      return missed;
    }
    try {
      return await _transport.keptAfter(family, after, limit: replayLimit);
    } on Object catch (error) {
      _log.warning(
        'events not replayed',
        fields: {'family': family, 'reason': '$error'},
      );
      return missed;
    }
  }

  /// Marks among the kept events of [family] that some changes were never
  /// published, so that a replay from before now tells its client to read
  /// the state again; does nothing for a family that keeps no event.
  ///
  /// The realtime of a table marks one when it starts being followed after
  /// a time nobody followed it, since its changes were not captured then.
  Future<void> markGap(String family) async {
    if (!_keeps.containsKey(family)) return;
    await _transport.markGap(family, keep: maxKept);
  }

  /// How each family of topics shows an event to one caller, by name, for
  /// the families whose events depend on who follows them.
  static final Map<String, TopicView> _views = {};

  /// Makes [view] how a socket shows an event of a topic named [name] to
  /// its caller, replacing the one registered before.
  ///
  /// The realtime of a table whose rows not every caller reads registers
  /// one: the event on the bus carries the key of the row alone, and each
  /// socket sends what its caller reads of the row now, or nothing.
  @internal
  static void viewWith(String name, TopicView view) => _views[name] = view;

  /// The view of the family of the topic [topicId], such as `todos` for
  /// `todos:7`, or null for a family whose events every follower receives
  /// as they are.
  @internal
  static TopicView? viewOf(String topicId) => _views[topicId.split(':').first];

  /// What each family of topics waits for before a socket that follows it
  /// opens, by name: for the topics of a table sent in realtime, that its
  /// changes are captured.
  static final Map<String, Future<void> Function()> _preparations = {};

  /// Makes [prepare] what a socket that follows a topic named [name]
  /// waits for before it opens, replacing the one registered before.
  ///
  /// The realtime of a table registers one, since an operation only it
  /// watches is captured only while the table is followed: a client that
  /// read the state of the table once its socket opened would otherwise
  /// miss a change made in between.
  @internal
  static void prepareWith(String name, Future<void> Function() prepare) =>
      _preparations[name] = prepare;

  /// Runs what each family of [topics] waits for before its events reach
  /// this bus ([prepareWith]), once per family, all together; completes at
  /// once for families that wait for nothing.
  ///
  /// `Subscription` awaits it before the `open` frame, so a client reads
  /// its state only once every change of it is on its way.
  ///
  /// Throws a [Refusal.unavailable] when a family could not be prepared,
  /// such as the database being out of reach.
  Future<void> prepare(Iterable<Topic> topics) async {
    final preparations = [
      for (final name in {for (final topic in topics) topic.name})
        ?_preparations[name],
    ];
    if (preparations.isEmpty) return;
    try {
      await Future.wait([for (final prepare in preparations) prepare()]);
    } on Refusal {
      rethrow;
    } on Object catch (error) {
      throw Refusal.unavailable('The topics could not be followed: $error');
    }
  }

  /// Whether a stream of [listen] follows a topic named [name], the topic
  /// itself or one of its keys.
  bool follows(String name) => _listeners.keys.any(
    (id) => id == name || id.startsWith('$name:'),
  );

  /// Ends every stream of [listen] that follows a topic named [name], as
  /// the streams end when the subscription to the other instances breaks,
  /// so that their sockets close with 4503 and their clients follow the
  /// topics again and read the state.
  ///
  /// The realtime of a table calls it when the capture of its changes
  /// lapsed: its followers would otherwise wait for events nothing sends.
  @internal
  void endFollowersOf(String name) {
    final ended = <StreamController<RealtimeEvent>>{};
    for (final MapEntry(key: id, value: listeners) in _listeners.entries) {
      if (id == name || id.startsWith('$name:')) ended.addAll(listeners);
    }
    for (final listeners in _listeners.values) {
      listeners.removeAll(ended);
    }
    _listeners.removeWhere((_, listeners) => listeners.isEmpty);
    for (final controller in ended) {
      unawaited(controller.close());
    }
  }

  /// The events published on [topics] from now on, until the stream is
  /// cancelled.
  ///
  /// ```dart
  /// bus.listen([Topic('todo', '7')]).listen((event) => print(event.data));
  /// ```
  Stream<RealtimeEvent> listen(Iterable<Topic> topics) {
    final ids = {for (final topic in topics) topic.id};
    late final StreamController<RealtimeEvent> controller;
    controller = StreamController<RealtimeEvent>(
      onListen: () {
        for (final id in ids) {
          _listeners.putIfAbsent(id, () => {}).add(controller);
        }
      },
      onCancel: () {
        for (final id in ids) {
          final listeners = _listeners[id];
          listeners?.remove(controller);
          if (listeners != null && listeners.isEmpty) _listeners.remove(id);
        }
      },
    );
    return controller.stream;
  }

  /// Closes the connection to the other instances and ends every stream.
  Future<void> close() async {
    presence.close();
    await _transport.close();
    await Future.wait([for (final c in _takeListeners()) c.close()]);
  }

  /// Ends every stream of [listen], leaving the transport open, once the
  /// subscription to the other instances broke and came back.
  ///
  /// What was published in between never reached this instance, so a
  /// client that keeps its stream would hold a gap it cannot see. Ending
  /// the streams closes the sockets of `Subscription` routes with
  /// `Subscription.goingAwayCode`, 4503, and their clients connect again
  /// and read the current state, as they do on connecting.
  void _endListeners() {
    for (final controller in _takeListeners()) {
      unawaited(controller.close());
    }
  }

  /// Every stream of [listen], each once even when it follows several
  /// topics, after forgetting them all.
  Set<StreamController<RealtimeEvent>> _takeListeners() {
    final controllers = {for (final set in _listeners.values) ...set};
    _listeners.clear();
    return controllers;
  }

  /// Hands the event [payload] on [topicId] to the clients following it,
  /// once it reads as one JSON value.
  ///
  /// Every event this process publishes is JSON, but what arrives on the
  /// channel comes from whoever can `PUBLISH` on the server: a payload such
  /// as `1,"type":"error"` would add its own members to the frame
  /// `RealtimeEvent.frame` writes around it. Such a payload is logged and
  /// dropped; the check runs only for a topic a client of this instance
  /// follows.
  void _deliver(String topicId, String payload, String? id) {
    final listeners = _listeners[topicId];
    if (listeners == null) return;
    if (!_isJson(payload)) {
      _log.warning(
        'event dropped, its payload is not JSON',
        fields: {'topic': topicId},
      );
      return;
    }
    final event = RealtimeEvent(topicId, payload, id: id);
    for (final controller in [...listeners]) {
      controller.add(event);
    }
  }

  /// Whether [payload] is one JSON value, as `jsonEncode` writes it.
  ///
  /// ```dart
  /// RealtimeBus._isJson('{"done":true}'); // true
  /// RealtimeBus._isJson('1,"type":"error"'); // false
  /// ```
  static bool _isJson(String payload) {
    try {
      jsonDecode(payload);
      return true;
    } on FormatException {
      return false;
    }
  }
}
