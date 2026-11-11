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

/// The presences of the sockets of this instance, held in Valkey.
library;

import 'dart:async';
import 'dart:convert';

import 'package:engine/kit.dart'
    show
        presenceField,
        presenceJoin,
        presenceLeave,
        readPresenceChange,
        readPresenceField;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/presence.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the presences, whose lines carry the scope `realtime`.
const Logger _log = Logger('realtime');

/// The presences the sockets of this instance hold, and the changes the
/// instances tell each other.
///
/// Each presence is one field of a hash of Valkey per topic, under the
/// reference of its socket, holding its key, its state and the moment it
/// lapses, [lease] ahead; this instance holds its own again every
/// [renewal], and the hash itself expires once nobody holds it. A socket
/// that closes removes its field and tells its departure. An instance that
/// stops without a word leaves fields that lapse: every instance whose
/// sockets are on the topic looks for them each [renewal], removes them,
/// and the one whose removal took tells their departure, so a ghost lasts
/// a minute at most and is told once.
///
/// The field and the changes are written and read by `engine-kit`, the same
/// for every language, so the instances of a fleet in Dart and in
/// TypeScript see each other's presences; a state is handed on as the JSON
/// it was written in.
///
/// The bus owns one, which `Subscription` reaches through it:
///
/// ```dart
/// final members = await board.join(presence, ref);
/// board.changes('room:7').listen(send);
/// await board.leave(presence, ref);
/// ```
@internal
final class PresenceBoard {
  /// The board over [_transport].
  PresenceBoard(this._transport);

  /// How long a presence lasts unless held again, forty-five seconds.
  static const Duration lease = Duration(seconds: 45);

  /// How often this instance holds its presences again and looks for the
  /// lapsed ones, fifteen seconds.
  static const Duration renewal = Duration(seconds: 15);

  /// How long the hash of a topic lasts once nobody holds a presence on
  /// it, a minute.
  static const Duration _keep = Duration(minutes: 1);

  /// The largest change of presence read from Valkey, past which it is
  /// dropped: a state and what goes around it.
  static const int _maxChangeBytes = Presence.maxStateBytes + 512;

  /// Where presences are held and changes go.
  final RealtimeTransport _transport;

  /// The presences of the sockets of this instance, by reference.
  final Map<String, _Held> _held = {};

  /// The listeners of the changes of each topic.
  final Map<String, Set<StreamController<PresenceChange>>> _listeners = {};

  /// The timer that holds the presences again, while one is held.
  Timer? _renewing;

  /// The renewal under way, or null between two.
  Future<void>? _renewal;

  /// How many topics one renewal holds again at once, 32.
  static const int _renewedAtOnce = 32;

  /// Holds [presence] for the socket [ref], tells its arrival, and answers
  /// who is on its topic now, this socket included, by reference.
  ///
  /// Throws a `Refusal.unavailable` when Valkey does not take it.
  Future<Map<String, PresenceJoin>> join(Presence presence, String ref) async {
    final held = _Held(presence.topic.id, presence.key, presence.state);
    _held[ref] = held;
    _renewing ??= Timer.periodic(renewal, (_) => unawaited(renewNow()));
    await _hold(held.topicId, {ref: held});
    await _transport.publishPresence(held.topicId, _joinOf(ref, held));
    return _members(held.topicId);
  }

  /// Replaces the state of the presence of [ref] by [state], encoded as
  /// JSON, and tells it; does nothing for a socket that holds none.
  Future<void> track(String ref, String state) async {
    final held = _held[ref];
    if (held == null) return;
    held.state = state;
    await _hold(held.topicId, {ref: held});
    await _transport.publishPresence(held.topicId, _joinOf(ref, held));
  }

  /// Removes the presence of [ref] and tells its departure; does nothing
  /// for a socket that holds none.
  Future<void> leave(String ref) async {
    final held = _held.remove(ref);
    if (held == null) return;
    if (_held.isEmpty) {
      _renewing?.cancel();
      _renewing = null;
    }
    await _drop(held.topicId, ref, held.key);
  }

  /// The changes of who is on [topicId] from now on, until the stream is
  /// cancelled.
  Stream<PresenceChange> changes(String topicId) {
    late final StreamController<PresenceChange> controller;
    controller = StreamController(
      onListen: () => _listeners.putIfAbsent(topicId, () => {}).add(controller),
      onCancel: () {
        final listeners = _listeners[topicId];
        listeners?.remove(controller);
        if (listeners != null && listeners.isEmpty) _listeners.remove(topicId);
      },
    );
    return controller.stream;
  }

  /// Hands the change [payload] that arrived on [topicId] to its
  /// listeners, once it reads as a change of presence; drops and logs one
  /// that does not, which only whoever can publish on Valkey could send.
  void received(String topicId, String payload) {
    final listeners = _listeners[topicId];
    if (listeners == null) return;
    final change = _changeOf(payload);
    if (change == null) {
      _log.warning(
        'presence dropped, it is not a change of presence',
        fields: {'topic': topicId},
      );
      return;
    }
    for (final controller in [...listeners]) {
      controller.add(change);
    }
  }

  /// Stops holding the presences of this instance again; those still held
  /// lapse within [lease].
  void close() {
    _renewing?.cancel();
    _renewing = null;
    _held.clear();
  }

  /// Holds again every presence of this instance and removes the lapsed
  /// ones, as the timer does every [renewal]; answers the renewal under
  /// way when one is, rather than starting a second.
  ///
  /// An instance whose sockets are on many topics may take longer than
  /// [renewal] to renew them, and a timer that started a renewal on every
  /// tick would then run them side by side, each adding its round trips
  /// to Valkey while the one before it is still at work.
  @visibleForTesting
  Future<void> renewNow() =>
      _renewal ??= _renew().whenComplete(() => _renewal = null);

  /// Holds again every presence of this instance, then removes and tells
  /// the lapsed presences of the topics its sockets are on, [_renewedAtOnce]
  /// topics at a time, so that the round trips of one topic do not wait for
  /// those of the topics before it.
  Future<void> _renew() async {
    final byTopic = <String, Map<String, _Held>>{};
    for (final MapEntry(key: ref, value: held) in _held.entries) {
      byTopic.putIfAbsent(held.topicId, () => {})[ref] = held;
    }
    final topics = byTopic.entries.toList();
    for (var start = 0; start < topics.length; start += _renewedAtOnce) {
      await Future.wait([
        for (final MapEntry(key: topicId, value: entries)
            in topics.skip(start).take(_renewedAtOnce))
          _renewTopic(topicId, entries),
      ]);
    }
  }

  /// Holds again [entries] on [topicId], then removes and tells its lapsed
  /// presences; a failure is logged, and the next renewal tries again.
  Future<void> _renewTopic(String topicId, Map<String, _Held> entries) async {
    try {
      await _hold(topicId, entries);
      await _members(topicId);
    } on Object catch (error) {
      _log.warning(
        'presences not held again',
        fields: {'topic': topicId, 'reason': '$error'},
      );
    }
  }

  /// Writes [entries] on [topicId], each lapsing [lease] from now.
  Future<void> _hold(String topicId, Map<String, _Held> entries) {
    final until = DateTime.now().add(lease).millisecondsSinceEpoch;
    return _transport.holdPresence(topicId, {
      for (final MapEntry(key: ref, value: held) in entries.entries)
        ref: presenceField(held.key, held.state, until),
    }, keep: _keep);
  }

  /// Who is on [topicId] now, by reference, after removing and telling the
  /// presences that lapsed.
  Future<Map<String, PresenceJoin>> _members(String topicId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final members = <String, PresenceJoin>{};
    for (final MapEntry(key: ref, :value) in (await _transport.presenceOn(
      topicId,
    )).entries) {
      switch (readPresenceField(value)) {
        case (:final key, state: _, :final until) when until < now:
          await _drop(topicId, ref, key);
        case (:final key, :final state, until: _):
          members[ref] = PresenceJoin(ref, key, state);
        case null:
          await _transport.dropPresence(topicId, ref);
      }
    }
    return members;
  }

  /// Removes the presence [ref] of [key] from [topicId], and tells its
  /// departure when this removal took it.
  Future<void> _drop(String topicId, String ref, String key) async {
    if (await _transport.dropPresence(topicId, ref)) {
      await _transport.publishPresence(topicId, presenceLeave(ref, key));
    }
  }

  /// The change that tells the arrival of [ref], [held].
  static String _joinOf(String ref, _Held held) =>
      presenceJoin(ref, held.key, held.state);

  /// The change [payload] reads as, or null for another shape or one
  /// past [_maxChangeBytes].
  static PresenceChange? _changeOf(String payload) {
    if (utf8.encode(payload).length > _maxChangeBytes) return null;
    return switch (readPresenceChange(payload)) {
      (:final ref, :final key, state: final String state) => PresenceJoin(
        ref,
        key,
        state,
      ),
      (:final ref, :final key, state: null) => PresenceLeave(ref, key),
      null => null,
    };
  }
}

/// The presence one socket of this instance holds.
final class _Held {
  /// The presence on [topicId] under [key], with [state].
  _Held(this.topicId, this.key, this.state);

  /// The topic it is on.
  final String topicId;

  /// Whose presence it is.
  final String key;

  /// Its state, encoded as JSON, which `track` replaces.
  String state;
}
