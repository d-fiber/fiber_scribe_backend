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

part of '../../runtime.dart';

/// The logger of the sockets of the `Subscription` routes, whose lines
/// carry the scope `realtime`.
const Logger _sessionLog = Logger('realtime');

/// One open WebSocket of a [Subscription] route: the events it forwards and
/// the messages it answers, until either side closes it.
///
/// The session ends the same way whoever ends it: the client closes, its
/// connection breaks, a ping goes unanswered, the route fails, the client
/// floods, reads too slowly or holds the socket past its age, or the bus
/// closes. It then stops following its topics at once, so the bus forgets
/// them, closes its side of the socket, sends nothing more, so an answer
/// still running when the client left writes into nothing, and gives back
/// the place of its caller ([onEnd]).
///
/// It keeps the limits of its route: the rate of the messages of the
/// client, a token bucket of [Subscription.maxMessagesPerSecond]; the age
/// of the socket, [Subscription.maxSocketAge]; and the bytes waiting for
/// the client, against [Subscription.maxBufferedBytes], which the
/// [RouteSocket] it was opened with counts ([RouteSocket.sendUtf8Text]).
final class _RealtimeSession {
  /// The session of [_route] for the client of [_context] on [_socket],
  /// whose events come from [_hub], null when it follows no topic, shown to
  /// [follower]; [onEnd] runs once, when it ends.
  _RealtimeSession(
    this._route,
    this._context,
    this._socket,
    this._hub, {
    required this.follower,
    required this.onEnd,
  }) : _rate = _route.maxMessagesPerSecond,
       _tokens = _route.maxMessagesPerSecond.toDouble(),
       _refilledAt = _clock.elapsedMicroseconds;

  /// The clock of the message rate, read in microseconds since it started,
  /// which moves forward whatever happens to the time of day.
  static final _clock = Stopwatch()..start();

  /// What draws the share of [Subscription.maxSocketAge] a socket lives.
  static final _random = Random();

  /// The UTF-8 bytes of the frame of each event, encoded once for every
  /// session of the instance that sends it, instead of once per socket.
  static final _frames = Expando<Uint8List>('scribe.realtime.frame');

  /// What runs when the session ends, to give back the place of its caller.
  final void Function() onEnd;

  /// The caller of the request that opened the socket, under whose rights
  /// the events of a table whose rows not every caller reads are shown.
  final Caller follower;

  /// The events shown so far, each after the one before, so that their
  /// views keep the order of the bus.
  Future<void> _shown = Future.value();

  /// How many events wait for their view.
  var _viewing = 0;

  /// The presence this socket holds, or null.
  Presence? _presence;

  /// The reference of this socket among the presences of every instance.
  late final String _ref = _referenceOf(_random);

  /// The changes of who is on the topic of [_presence].
  StreamSubscription<PresenceChange>? _presenceChanges;

  /// The route whose [Subscription.receive] answers the messages.
  final Subscription _route;

  /// The context of the request that opened the socket.
  final RequestContext _context;

  /// The WebSocket to the client.
  final RouteSocket _socket;

  /// Where the events come from, or null for a route that follows nothing.
  final RealtimeBus? _hub;

  /// The [Subscription.maxMessagesPerSecond] of the route, read once.
  final int _rate;

  /// The messages the client may still send at once, up to [_rate].
  double _tokens;

  /// When [_tokens] was last filled, on [_clock].
  int _refilledAt;

  /// The events forwarded to the client, while the socket is open.
  StreamSubscription<RealtimeEvent>? _events;

  /// What closes the socket once it reached its age.
  Timer? _aging;

  /// The messages still to answer, answered one after the other.
  Future<void> _answered = Future.value();

  /// How many messages wait for their answer, the one being answered
  /// included.
  var _pending = 0;

  /// Whether the socket is still open on this side.
  var _open = true;

  /// Starts forwarding the events of [topics] and answering messages,
  /// until the socket closes or reaches [Subscription.maxSocketAge].
  ///
  /// [since] holds, for each family the client followed before, the place
  /// of the last event it received: the events kept since go to the client
  /// first, in order, then those that arrived meanwhile and after, each
  /// once ([_replay]).
  ///
  /// With [presence], the socket holds it while it is open ([_hold]).
  void start(
    List<Topic> topics, {
    Map<String, String> since = const {},
    Presence? presence,
  }) {
    _sendText(openFrame());
    final hub = _hub;
    if (hub != null && presence != null) unawaited(_hold(hub, presence));
    if (hub != null && topics.isNotEmpty) {
      final followed = {for (final topic in topics) topic.id: topic};
      final names = {for (final topic in topics) topic.name};
      final replayed = {
        for (final MapEntry(key: family, value: after) in since.entries)
          if (names.contains(family)) family: after,
      };
      var waiting = replayed.isEmpty ? null : <RealtimeEvent>[];
      _events = hub.listen(topics).listen(
        (event) {
          final held = waiting;
          if (held == null) return _forward(event, followed);
          if (held.length >= Subscription.maxPendingEvents) {
            return _close(Subscription.slowReaderCode, 'too slow');
          }
          held.add(event);
        },
        onDone: () => _close(Subscription.goingAwayCode, 'going away'),
      );
      if (replayed.isNotEmpty) {
        unawaited(
          _replay(hub, replayed, followed).then((last) {
            final held = waiting ?? const <RealtimeEvent>[];
            waiting = null;
            for (final event in held) {
              if (_after(event, last)) _forward(event, followed);
            }
          }),
        );
      }
    }
    _aging = Timer(
      _lifeOf(_route.maxSocketAge),
      () => _close(Subscription.goingAwayCode, 'reconnect'),
    );
    _socket.messages.listen(
      _received,
      onDone: () => _close(null, null),
      onError: (Object _) => _close(null, null),
      cancelOnError: true,
    );
  }

  /// Holds [presence] for this socket: follows the changes of its topic,
  /// then tells its arrival and sends who is there, then each change.
  ///
  /// A change that arrives before the list is sent after it, so the client
  /// starts from the whole state, unless the list holds it already, as it
  /// holds the arrival of this socket. A board Valkey
  /// does not answer closes the socket with 4503, so its client connects
  /// again rather than show nobody.
  Future<void> _hold(RealtimeBus hub, Presence presence) async {
    _presence = presence;
    final topicId = presence.topic.id;
    List<PresenceChange>? early = [];
    _presenceChanges = hub.presence.changes(topicId).listen((change) {
      final waiting = early;
      if (waiting != null) {
        waiting.add(change);
      } else {
        _sendText(_presenceFrame(topicId, change));
      }
    });
    try {
      final members = await hub.presence.join(presence, _ref);
      if (!_open) return;
      _sendText(
        presenceStateFrame(topicId, [
          for (final PresenceJoin(:ref, :key, :state) in members.values)
            (ref: ref, key: key, state: state),
        ]),
      );
      final waiting = early;
      early = null;
      for (final change in waiting) {
        final listed = switch (change) {
          PresenceJoin(:final ref, :final state) =>
            members[ref]?.state == state,
          PresenceLeave(:final ref) => !members.containsKey(ref),
        };
        if (!listed) _sendText(_presenceFrame(topicId, change));
      }
    } on Object catch (error) {
      _sessionLog.warning(
        'presence not held, socket closed',
        fields: {'topic': topicId, 'reason': '$error'},
      );
      _close(Subscription.goingAwayCode, 'going away');
    }
  }

  /// Whether [message] is a `track` frame of a socket whose presence the
  /// client may replace, which it then replaces instead of handing the
  /// message to [Subscription.receive]; a state too large is answered with
  /// an `error` frame.
  bool _tracking(Object? message) {
    final presence = _presence;
    final hub = _hub;
    if (presence == null || !presence.tracks || hub == null) return false;
    if (message is! String) return false;
    final encoded = readTrackFrame(message);
    if (encoded != null) {
      if (utf8.encode(encoded).length > Presence.maxStateBytes) {
        _error(
          const Refusal.invalid(
            'A presence holds at most ${Presence.maxStateBytes} bytes.',
          ),
        );
        return true;
      }
      unawaited(
        hub.presence.track(_ref, encoded).catchError((Object error) {
          _sessionLog.warning(
            'presence not tracked',
            fields: {'reason': '$error'},
          );
        }),
      );
      return true;
    }
    return false;
  }

  /// A reference for a socket, 16 random bytes in hexadecimal, which no
  /// two sockets of any instance share.
  static String _referenceOf(Random random) => [
    for (var index = 0; index < 16; index++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// Sends the events each family of [since] kept after the place the
  /// client gave, through [_forward], and answers the place of the last one
  /// sent by family; sends a `gap` frame for a family whose replay is not
  /// whole, which tells the client to read its state again.
  Future<Map<String, String>> _replay(
    RealtimeBus hub,
    Map<String, String> since,
    Map<String, Topic> followed,
  ) async {
    final last = <String, String>{};
    for (final MapEntry(key: family, value: after) in since.entries) {
      final kept = await hub.replay(family, after);
      if (!_open) return last;
      if (!kept.complete) {
        _sendText(gapFrame(family));
        continue;
      }
      last[family] = after;
      for (final event in kept.events) {
        if (followed.containsKey(event.topicId)) _forward(event, followed);
        last[family] = event.id!;
      }
    }
    return last;
  }

  /// Whether [event], which arrived during a replay, comes after the last
  /// event the replay of its family sent, by [last], so that none is sent
  /// twice.
  static bool _after(RealtimeEvent event, Map<String, String> last) {
    final id = event.id;
    final replayed = last[event.topicId.split(':').first];
    return id == null ||
        replayed == null ||
        RealtimeEvent.compareIds(id, replayed) > 0;
  }

  /// Sends [event] to the client, as it is or, for a family with a view,
  /// as the view shows it to [follower] on its topic of [followed], after
  /// every event before it.
  ///
  /// A view that fails, the database out of reach, closes the socket with
  /// 4503, and its client follows the topics again and reads the state; a
  /// socket with more than [Subscription.maxPendingEvents] events waiting
  /// for their view closes with [Subscription.slowReaderCode].
  void _forward(RealtimeEvent event, Map<String, Topic> followed) {
    final view = RealtimeBus.viewOf(event.topicId);
    final topic = followed[event.topicId];
    if (view == null || topic == null) {
      _send(_frames[event] ??= utf8.encode(event.frame));
      return;
    }
    if (_viewing >= Subscription.maxPendingEvents) {
      _close(Subscription.slowReaderCode, 'too slow');
      return;
    }
    _viewing++;
    _shown = _shown
        .then((_) async {
          if (!_open) return;
          try {
            final shown = await view(event, follower, topic);
            if (shown != null) {
              _send(_frames[shown] ??= utf8.encode(shown.frame));
            }
          } on Object catch (error) {
            _sessionLog.warning(
              'event not shown, socket closed',
              fields: {'topic': event.topicId, 'reason': '$error'},
            );
            _close(Subscription.goingAwayCode, 'going away');
          }
        })
        .whenComplete(() => _viewing--);
  }

  /// How long a socket of [age] lives: [age] less a random share of up to
  /// a tenth of it, so the sockets opened together close apart.
  static Duration _lifeOf(Duration age) =>
      age - age * (_random.nextDouble() / 10);

  /// QueueCapability [message] behind the ones still to answer, or closes the
  /// socket when the client is past [Subscription.maxMessagesPerSecond] or
  /// [Subscription.maxPendingMessages] ahead.
  void _received(Object? message) {
    if (!_takeToken() || _pending >= Subscription.maxPendingMessages) {
      _close(Subscription.tooManyMessagesCode, 'too many messages');
      return;
    }
    if (_tracking(message)) return;
    _pending++;
    _answered = _answered
        .then((_) => _open ? _answer(message) : null)
        .whenComplete(() => _pending--);
  }

  /// Whether the client may send one more message now, taking it from
  /// [_tokens] after filling them for the time gone by.
  bool _takeToken() {
    final now = _clock.elapsedMicroseconds;
    _tokens = min(
      _rate.toDouble(),
      _tokens + (now - _refilledAt) * _rate / Duration.microsecondsPerSecond,
    );
    _refilledAt = now;
    if (_tokens < 1) return false;
    _tokens -= 1;
    return true;
  }

  /// Sends [frame], the UTF-8 text of one frame, to the client, unless the
  /// socket closed; closes the socket instead when the bytes waiting for
  /// the client would pass [Subscription.maxBufferedBytes].
  void _send(List<int> frame) {
    if (!_open) return;
    if (!_socket.sendUtf8Text(frame)) {
      _close(Subscription.slowReaderCode, 'too slow');
    }
  }

  /// Ends the session: stops following the topics and closes this side of
  /// the socket, with [code] and [reason] when this side decides, once.
  void _close(int? code, String? reason) {
    if (!_open) return;
    _open = false;
    _aging?.cancel();
    unawaited(_events?.cancel());
    unawaited(_presenceChanges?.cancel());
    final hub = _hub;
    if (_presence != null && hub != null) {
      unawaited(
        hub.presence.leave(_ref).catchError((Object error) {
          _sessionLog.warning(
            'presence not left, it lapses',
            fields: {'reason': '$error'},
          );
        }),
      );
    }
    _socket.close(code, reason).ignore();
    onEnd();
  }

  /// Answers one [frame] of the client.
  ///
  /// A frame is read within the bounds of a JSON body a client sends, 128
  /// levels and 1000 members to an object ([_checkJsonShape]): one past
  /// them gets an `invalid` error frame and the socket stays open.
  Future<void> _answer(Object? frame) async {
    if (frame is! String) {
      return _error(const Refusal.invalid('Expected a JSON text message.'));
    }
    final Object? message;
    try {
      _checkJsonShape(frame);
      message = jsonDecode(frame);
    } on Refusal catch (refusal) {
      return _error(refusal);
    } on FormatException {
      return _error(const Refusal.invalid('Expected a JSON text message.'));
    }
    try {
      final reply = await _route.receive(
        _route._messages.context(_context, message),
      );
      _sendText(replyFrame(jsonEncode(reply)));
    } on Refusal catch (refusal) {
      _error(refusal);
    } on Object {
      _close(Subscription.internalErrorCode, 'internal error');
    }
  }

  /// Sends [refusal] to the client as an `error` frame,
  /// `{"type":"error","error":{"kind":...,"message":...}}`.
  void _error(Refusal refusal) => _sendText(
    errorFrame(refusal.kind.name, refusal.message, field: refusal.field),
  );

  /// Sends [frame], the text of a frame `engine-kit` wrote, to the client,
  /// unless the socket closed.
  void _sendText(String frame) => _send(utf8.encode(frame));

  /// The `presence` frame that tells [change] on [topicId]:
  /// `{"type":"presence","topic":...,"joins":{...},"leaves":{...}}`, by
  /// key, a departure without its state.
  static String _presenceFrame(String topicId, PresenceChange change) =>
      switch (change) {
        PresenceJoin(:final ref, :final key, :final state) => presenceJoinFrame(
          topicId,
          (ref: ref, key: key, state: state),
        ),
        PresenceLeave(:final ref, :final key) => presenceLeaveFrame(
          topicId,
          ref,
          key,
        ),
      };
}

/// The type [M] the messages of a [Subscription] are decoded as.
final class _MessageType<M> {
  /// The type [M].
  _MessageType();

  /// The context of [message], a decoded JSON value, for the request of
  /// [context].
  ///
  /// Throws a [Refusal.invalid] when [message] is not an [M], which the
  /// session answers with an `error` frame.
  ReceiveContext<M> context(RequestContext context, Object? message) =>
      ReceiveContext<M>(context, _fromJson<M>(message));
}
