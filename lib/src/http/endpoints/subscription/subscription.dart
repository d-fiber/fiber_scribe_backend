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

/// The base of a class that keeps a WebSocket open with its client: events
/// go to the client with [send], messages come from it with [receive].
///
/// The names say the direction from the server: it sends to the client, it
/// receives from it.
///
/// A class overrides one or both. [send] runs before the WebSocket opens:
/// it checks that the client may follow what it asks for and returns the
/// list of [Topic]s it follows, which every event that
/// `RealtimeClient.publish` sends on them then reaches, on any instance; a
/// thrown [Refusal] refuses the connection (« Refused openings », below).
/// The
/// WebSocket opens only once the hub receives events from the other
/// instances, so an event published right after the client connected is
/// not lost. [send] takes no type: the opening of a WebSocket carries no
/// body, only the path, the query and the headers its context reads.
/// [receive] gets each message the client writes, decoded as the type its
/// signature names, `receive(ReceiveContext<ChatMessage> context)`, one at
/// a time in the order they arrive, and answers that client alone; a
/// message that does not fit that type is answered with an `error` frame
/// before [receive] runs.
/// Overriding neither leaves a socket that does nothing, which `scribe_cli`
/// reports and `scribe build` refuses.
///
/// The base opens the WebSocket itself once [send] accepted the client.
/// Every frame is a JSON object with a `type`:
///
/// | Frame | Sent when |
/// | --- | --- |
/// | `{"type":"open"}` | first, once the topics of [send] are followed |
/// | `{"type":"event","topic":"todo:7","data":...}` | an event is published on a topic of [send] |
/// | `{"type":"event","topic":"todo:7","id":"1729150000000-0","data":...}` | an event of a family that keeps its events, with its place |
/// | `{"type":"gap","family":"todos"}` | the events a family kept since the `since` of the opening could not all be replayed |
/// | `{"type":"reply","data":...}` | [receive] returns, null included |
/// | `{"type":"error","error":{"kind":...,"message":...}}` | [receive] throws a [Refusal], or the message is not JSON or does not fit its type |
///
/// Each message gets exactly one `reply` or `error`, in the order the
/// messages came, so a client pairs each answer with its message without
/// an identifier. The `open` frame tells a client that the socket is
/// live, rather than about to close with a refusal.
///
/// A refused opening, by the caller check, the rate limit, [send], the
/// count of sockets, a bus that is not ready or a family of topics that
/// could not be followed, such as a table whose database is out of reach,
/// answers its [Refusal] as
/// JSON with its status to a plain request. To a WebSocket upgrade, which
/// a browser lets no page read the status of, it opens the socket and
/// closes it at once, before the `open` frame, with [refusedCodeBase]
/// plus the status, 4404 for a [Refusal.missing], and the message of the
/// refusal as the reason, cut to the 123 bytes a close frame holds.
///
/// Any other exception from [receive] closes the socket with
/// [internalErrorCode], 4500. A message over [maxMessageBytes] closes it
/// with 1009, "message too big", before the server holds it. A client that
/// sends more than
/// [maxPendingMessages] messages ahead of the answers is closed with
/// [tooManyMessagesCode], and every socket of a server whose bus closes,
/// as when the server stops, with [goingAwayCode]. A client that leaves,
/// by closing, by a broken connection or by not answering a ping of
/// [heartbeat], stops following its topics at once, and an answer still
/// running when it left is dropped. Only the pages of the origin the
/// socket is opened on may open it, unless [allowedOrigins] names others.
///
/// Every socket has limits, each a getter a route may override: at most
/// [maxMessagesPerSecond] messages a second from its client, past which it
/// closes with [tooManyMessagesCode]; at most [maxSocketsPerCaller] open
/// at once for one account, or one address for a caller without an
/// account, past which an opening is refused with a 429; at most
/// [maxSocketAge] open, after which it closes with [goingAwayCode] and the
/// client opens a new one, so a session revoked since is not followed
/// forever; and at most [maxBufferedBytes] waiting for a client that
/// reads slower than events come, past which it closes with
/// [slowReaderCode].
///
/// ```dart
/// // lib/live.dart: @realtime RealtimeClient<ChatMessage> chat(RealtimeClientBuilder<ChatMessage> r) => r;
/// // routes/chat/[room].dart
/// class ChatLive extends Subscription {
///   @override
///   List<Topic> send(SendContext context) =>
///       [Realtime.chat.topic(context.param('room'))];
///
///   @override
///   Future<Object?> receive(ReceiveContext<ChatMessage> context) async {
///     await Realtime.chat.publish(context.message, key: context.param('room'));
///     return null;
///   }
/// }
/// ```
abstract class Subscription extends Endpoint<void> {
  /// A WebSocket endpoint, whose messages stay undecoded JSON until
  /// [typed] reads the type its [receive] takes.
  Subscription();

  /// [route], made to decode each message as the type its [receive] names.
  ///
  /// [receive] is declared `covariant`, so a route narrows its parameter to
  /// `ReceiveContext<ChatMessage>`, but the base cannot read that type: [typed]
  /// infers it from the tear-off [receiveOf] returns, whose static type is the
  /// route's own. The generated server wraps every [Subscription] in it; a
  /// test that serves a route by hand does the same. A route left unwrapped
  /// receives `ReceiveContext<Object?>`, which fails a narrower [receive] at its
  /// first message. It returns a [Subscription] rather than an [S]: a
  /// return of [S] would let the list it goes in, a list of endpoints,
  /// widen [S] to the base, whose `receive` names no type.
  ///
  /// ```dart
  /// Endpoints([Subscription.typed(ChatLive(), (route) => route.receive)]);
  /// ```
  static Subscription typed<S extends Subscription, M>(
    S route,
    FutureOr<Object?> Function(ReceiveContext<M> context) Function(S route)
    receiveOf,
  ) {
    route._messages = _MessageType<M>();
    return route;
  }

  /// The type each message is decoded as, set by [typed].
  _MessageType<Object?> _messages = _MessageType<Object?>();

  /// The base of the close code of an opening refused with a [Refusal],
  /// 4000, to which its status is added: 4401, 4403, 4404, 4429, 4503.
  ///
  /// The codes past 4400 mirror the HTTP statuses, as the other codes of
  /// this class do; a client tells a refused opening from a socket closed
  /// later by the `open` frame, which a refused opening never sends.
  static const refusedCodeBase = 4000;

  /// The close code of a socket whose [receive] failed with something other
  /// than a [Refusal], 4500, like the HTTP status 500.
  ///
  /// It sits in the range 3000 to 4999 that the protocol leaves to
  /// applications, beside the other codes of this class, each an HTTP
  /// status plus 4000, so a client reads every close of scribe the same
  /// way rather than 1011 for this one alone.
  static const internalErrorCode = 4500;

  /// The close code of a socket whose client sent more than
  /// [maxPendingMessages] messages ahead of the answers, or more than
  /// [maxMessagesPerSecond], 4429, like the HTTP status 429.
  static const tooManyMessagesCode = 4429;

  /// The close code of the sockets of a server whose realtime bus closed,
  /// as it does when the server stops, and of a socket older than
  /// [maxSocketAge], 4503, like the HTTP status 503: the client may connect
  /// again, to another instance.
  static const goingAwayCode = 4503;

  /// The close code of a socket whose client reads slower than events
  /// come, past [maxBufferedBytes], 4408, like the HTTP status 408: the
  /// client may connect again, and reads the current state as at any
  /// opening, since it missed the events in between.
  static const slowReaderCode = 4408;

  /// How many messages of one client may wait for [receive], 16.
  ///
  /// The messages of a client are answered one at a time; one that sends
  /// faster than the route answers would otherwise pile its messages up in
  /// the memory of the server. Past this, the socket closes with
  /// [tooManyMessagesCode].
  static const maxPendingMessages = 16;

  /// How many events of a socket may wait for their view, 1000: the read
  /// of their row under the rights of its caller.
  ///
  /// Events of a table whose rows not every caller reads go to the client
  /// in their order, each once its row is read; a socket whose reads fall
  /// that far behind the events closes with [slowReaderCode], as one that
  /// reads too slowly does, rather than hold them all in memory.
  static const maxPendingEvents = 1000;

  /// The largest message a client may send, in bytes once encoded, 64 KiB
  /// unless a route overrides it.
  ///
  /// The bound is checked as the bytes arrive, before the server gathers
  /// the message, and a message past it closes the socket with code 1009,
  /// "message too big": a client cannot make the server hold a message of
  /// any size, which a route that has no use for large messages keeps
  /// small. A route that takes larger ones, a long text pasted in a chat
  /// say, raises it; every open socket of the route may then hold one such
  /// message while it is answered.
  ///
  /// ```dart
  /// @override
  /// int get maxMessageBytes => 256 * 1024;
  /// ```
  int get maxMessageBytes => RealtimeCapability.maxEventBytes;

  /// The place of the last event the client received of each family, from
  /// the `since` parameter of its opening, `todos:1729150000000-0,chat:...`,
  /// which the SDK sends when it connects again.
  ///
  /// A pair that names no family or no place is left out, and at most
  /// [maxTopics] pairs are read, so a forged parameter costs nothing.
  ///
  /// ```dart
  /// Subscription.sinceOf('todos:5-0,bad'); // {todos: 5-0}
  /// ```
  @visibleForTesting
  static Map<String, String> sinceOf(String? text) {
    if (text == null || text.isEmpty) return const {};
    final since = <String, String>{};
    for (final pair in text.split(',').take(maxTopics)) {
      final colon = pair.indexOf(':');
      if (colon <= 0) continue;
      final family = pair.substring(0, colon);
      final id = pair.substring(colon + 1);
      if (Topic.isName(family) && RealtimeEvent.isId(id)) since[family] = id;
    }
    return since;
  }

  /// How many topics one socket may follow, 100; a [send] that returns
  /// more is refused with a 400 before the socket opens.
  static const maxTopics = 100;

  @override
  HttpMethod get method => HttpMethod.get;

  /// How often the server pings the client, fifteen seconds unless a route
  /// overrides it.
  ///
  /// A client that stops answering is disconnected after a ping goes
  /// unanswered, and stops following its topics; a shorter period frees
  /// them sooner and costs a frame per period per client.
  Duration get heartbeat => const Duration(seconds: 15);

  /// The origins whose pages may open this socket, such as
  /// `['https://app.example.com']`, or null, the default, for the origin
  /// the socket is opened on alone.
  ///
  /// A browser sends the cookies of the server with a WebSocket opened by
  /// any page, and the WebSocket has no rule of its own against other
  /// sites: without this check, a page of any site could open the socket
  /// in the name of a signed-in user and follow their topics. A page of
  /// another origin is refused with a 403 before the socket opens. The
  /// default compares the `Origin` the browser sends with the scheme, the
  /// host and the port of the request, read from `X-Forwarded-Proto` and
  /// `X-Forwarded-Host` behind a proxy that writes them. A route whose app
  /// lives on another origin, such as `app.example.com` for a server on
  /// `api.example.com`, lists it, and the list replaces the default; `*`
  /// in it lets any page in, for a socket that carries nothing private. A
  /// client outside a browser sends no origin and is not concerned.
  ///
  /// ```dart
  /// @override
  /// List<String> get allowedOrigins => ['https://app.example.com'];
  /// ```
  List<String>? get allowedOrigins => null;

  /// How many messages a second the client of one socket may send, 20
  /// unless a route overrides it; past it, the socket closes with
  /// [tooManyMessagesCode].
  ///
  /// Each message runs [receive], so a client that floods a socket makes
  /// the server work for each one, and [maxPendingMessages] alone bounds
  /// only what waits, not how fast it comes. The count is a bucket of as
  /// many messages as the rate, filled again at that rate: a burst of 20
  /// passes, then 20 a second. The socket closes rather than refusing each
  /// message past the rate, since a refusal is a frame the server writes
  /// for every frame the client sends, and a client that keeps flooding
  /// would have the server write as fast as it reads. A route that takes
  /// a stream of small messages, the cursor of an editor say, raises it.
  ///
  /// ```dart
  /// @override
  /// int get maxMessagesPerSecond => 60;
  /// ```
  int get maxMessagesPerSecond => 20;

  /// How many sockets one caller may hold open at once on this instance,
  /// across every [Subscription] route, 100 unless a route overrides it;
  /// past it, an opening is refused with a 429 before the socket opens.
  ///
  /// Each open socket holds memory and a connection until it closes, so a
  /// caller that opens sockets without end would hold the server. A caller
  /// that proved an account counts on it wherever it connects from, any
  /// other on its address, an IPv6 address by its /64, like a rate limit.
  /// The count lives in the memory of the instance, so with several
  /// instances a caller may hold this many on each; a count shared through
  /// Valkey would cost a round trip at each opening and each closing, and
  /// leave counts behind when an instance stops. An office or a school
  /// behind one address may need more anonymous sockets.
  ///
  /// ```dart
  /// @override
  /// int get maxSocketsPerCaller => 500;
  /// ```
  int get maxSocketsPerCaller => 100;

  /// How long a socket may stay open, fifteen minutes unless a route
  /// overrides it; it then closes with [goingAwayCode], and the client
  /// opens a new one.
  ///
  /// [send] checks the caller once, when the socket opens, so a session
  /// revoked or an account whose rights changed since would otherwise keep
  /// receiving events for as long as the client stays connected. Fifteen
  /// minutes is the life of a common access token. Each socket closes
  /// somewhere in the last tenth of the age, at random, so the sockets
  /// opened together, at a deploy say, do not all come back at once.
  ///
  /// ```dart
  /// @override
  /// Duration get maxSocketAge => const Duration(hours: 1);
  /// ```
  Duration get maxSocketAge => const Duration(minutes: 15);

  /// How many bytes of events and replies may wait in the memory of the
  /// server for a client that reads slower than they come, one mebibyte
  /// unless a route overrides it; past it, the socket closes with
  /// [slowReaderCode].
  ///
  /// Once the network buffers toward a client are full, what the server
  /// sends waits in its memory, without a bound: a client that stops
  /// reading on a busy topic, or reads on a slow link, would make the
  /// server hold every event published while it lags. A mebibyte holds
  /// sixteen events of the largest size, `RealtimeCapability.maxEventBytes`. The
  /// bytes are counted as the socket hands them to the system under
  /// shelf_io, and as they wait in the engine for the client on the engine
  /// of `scribe/core/`, so the count costs no copy.
  ///
  /// ```dart
  /// @override
  /// int get maxBufferedBytes => 4 << 20;
  /// ```
  int get maxBufferedBytes => 1 << 20;

  /// The topics the client of [context] follows, all on the one
  /// WebSocket; empty, the default, for a route that only receives
  /// messages.
  ///
  /// A [Refusal] thrown here refuses the connection with its status before
  /// the WebSocket opens, such as a 404 for a todo that does not exist.
  ///
  /// ```dart
  /// @override
  /// List<Topic> send(SendContext context) =>
  ///     [todo.topic(context.param('id')), todos.topic()];
  /// ```
  FutureOr<List<Topic>> send(SendContext context) => const [];

  /// The presence the socket of [context] holds while it is open, or null,
  /// the default, for a route whose sockets are nobody's presence.
  ///
  /// The server holds it, tells its arrival and departure to every socket
  /// on its topic that holds a presence there too, and sends each of them
  /// who is there as a `presence` frame when it opens, then each change.
  /// With `tracks`, the client replaces its state by a
  /// `{"type":"track","state":...}` message, which `receive` never sees.
  /// A [Refusal] thrown here refuses the connection, as one from [send].
  ///
  /// ```dart
  /// @override
  /// Presence? presence(SendContext context) => Presence(
  ///   Realtime.room.topic(context.param('id')),
  ///   key: context.caller.account!.id,
  ///   state: {'name': 'Ada'},
  /// );
  /// ```
  FutureOr<Presence?> presence(SendContext context) => null;

  /// The reply to [ReceiveContext.message], one message the client of
  /// [context] wrote, decoded as the type a route names in place of
  /// `Object?`.
  ///
  /// The value is sent back to that client as a `reply` frame, null as a
  /// `reply` whose `data` is null, and a thrown [Refusal] as an `error`
  /// frame; the socket stays open in every case. The default refuses every message,
  /// for a route that only sends events.
  ///
  /// ```dart
  /// @override
  /// Object? receive(ReceiveContext<int> context) => context.message + 1;
  /// ```
  FutureOr<Object?> receive(covariant ReceiveContext<Object?> context) {
    throw const Refusal.invalid('This route takes no message.');
  }

  /// The answer to the WebSocket upgrade of [context] refused with
  /// [status] and [message]: a socket that closes at once with
  /// [refusedCodeBase] plus [status], and [message] as its reason.
  ///
  /// The handshake checks still answer as they do for any opening: a page
  /// of an origin the route does not allow gets its 403 before anything
  /// opens.
  Future<Response> _refuseOpening(
    RequestContext context, {
    required int status,
    required String message,
  }) => _closeRefused(
    context,
    status: status,
    message: message,
    allowedOrigins: allowedOrigins,
  );

  /// Opens the WebSocket once [send] chose the topics of the client, each
  /// family of them is ready to send its events (`RealtimeBus.prepare`),
  /// and the caller has a socket left of [maxSocketsPerCaller]; a
  /// [Refusal] that [send] throws answers before it opens, and so do the
  /// 503 of a family that could not be prepared and the 429 of a caller
  /// past its sockets.
  ///
  /// The socket is counted before the upgrade, so two openings at once
  /// cannot both pass the last place; the session gives it back when it
  /// ends, and an upgrade that answers without opening, a 403 for an
  /// origin say, gives it back at once.
  @override
  Future<Result> _run(RequestContext context) async {
    final topics = {...await send(SendContext(context))}.toList();
    final held = await presence(SendContext(context));
    if (topics.length > maxTopics) {
      throw const Refusal.invalid(
        'A socket follows at most $maxTopics topics.',
      );
    }
    final hub = topics.isEmpty && held == null ? null : RealtimeBus.current;
    await hub?.ready;
    await hub?.prepare(topics);
    final since = sinceOf(context.request.url.queryParameters['since']);
    final caller = _OpenSockets.callerOf(context.request);
    if (!_OpenSockets.take(caller, maxSocketsPerCaller)) {
      throw const Refusal.tooManyRequests(
        'Too many open sockets for this caller.',
      );
    }
    final upgrade = subscriptionUpgrade(
      (socket) => _RealtimeSession(
        this,
        context,
        socket,
        hub,
        follower: context.caller,
        onEnd: () => _OpenSockets.give(caller),
      ).start(topics, since: since, presence: held),
      allowedOrigins: allowedOrigins,
      pingInterval: heartbeat,
      maxMessageBytes: maxMessageBytes,
      maxBufferedBytes: maxBufferedBytes,
    );
    try {
      final refused = await upgrade(context);
      _OpenSockets.give(caller);
      return refused;
    } on shelf.HijackException {
      rethrow;
    } on Object {
      _OpenSockets.give(caller);
      rethrow;
    }
  }
}

/// The sockets of [Subscription] routes open on this instance, by caller,
/// against [Subscription.maxSocketsPerCaller].
///
/// A caller is the bucket a rate limit counts it on, `account:<id>` for
/// an account and `ip:<address>` for anyone else; a caller with no open
/// socket has no entry, so the map holds only the callers connected now.
/// A socket whose opening shelf never hands over, a connection that breaks
/// during the handshake, keeps its place until the process stops; it
/// would take a caller as many such breaks as its limit to be refused.
///
/// ```dart
/// final caller = _OpenSockets.callerOf(request);
/// if (!_OpenSockets.take(caller, 100)) throw const Refusal.tooManyRequests('...');
/// // when the socket closes
/// _OpenSockets.give(caller);
/// ```
abstract final class _OpenSockets {
  /// How many sockets each caller holds open.
  static final _open = <String, int>{};

  /// The bucket the caller of [request] counts on: its account when it
  /// proved one, its address otherwise, the address of the connection
  /// when no `requestScope` gave one.
  static String callerOf(Request request) {
    final scope = RequestScope.current;
    if (scope?.caller case AuthenticatedCaller(:final id)) {
      return RateBucket.account(id);
    }
    return RateBucket.address(
      scope?.ip ?? request.connectionInfo.remoteAddress.address,
    );
  }

  /// Takes one socket for [caller]: false, and nothing taken, when it
  /// already holds [limit].
  static bool take(String caller, int limit) {
    final open = _open[caller] ?? 0;
    if (open >= limit) return false;
    _open[caller] = open + 1;
    return true;
  }

  /// Gives back one socket of [caller].
  static void give(String caller) {
    final open = (_open[caller] ?? 1) - 1;
    if (open > 0) {
      _open[caller] = open;
    } else {
      _open.remove(caller);
    }
  }
}

/// [message] cut to the 123 bytes of UTF-8 a close frame holds as its
/// reason, without splitting a character.
String _closeReason(String message) {
  const limit = 123;
  if (utf8.encode(message).length <= limit) return message;
  final kept = StringBuffer();
  var bytes = 0;
  for (final rune in message.runes) {
    final size = utf8.encode(String.fromCharCode(rune)).length;
    if (bytes + size > limit) break;
    bytes += size;
    kept.writeCharCode(rune);
  }
  return kept.toString();
}

/// The answer to the WebSocket upgrade of [context] refused with [status]
/// and [message]: a socket that closes at once with
/// [Subscription.refusedCodeBase] plus [status], and [message] as its
/// reason, for the pages of [allowedOrigins] or of the same origin.
Future<Response> _closeRefused(
  RequestContext context, {
  required int status,
  required String message,
  List<String>? allowedOrigins,
}) async {
  final upgrade = subscriptionUpgrade(
    (socket) => unawaited(
      socket.close(
        Subscription.refusedCodeBase + status,
        _closeReason(message),
      ),
    ),
    allowedOrigins: allowedOrigins,
    pingInterval: const Duration(seconds: 15),
    maxMessageBytes: 1024,
    maxBufferedBytes: 1024,
  );
  return (await upgrade(context)).toResponse();
}

/// The middleware that answers a refused WebSocket upgrade by its close
/// code, whatever refused it: a middleware that returned the JSON of a
/// [Refusal], such as the 401 of `bearerAuthentication`, or one that threw
/// it.
///
/// A browser lets no page read the status of a refused upgrade, so a
/// socket that a middleware refuses would reach the client as a broken
/// connection, a 404 like a 401. This one opens it and closes it at once
/// with [Subscription.refusedCodeBase] plus the status and the message as
/// the reason, as a `Subscription` does for its own refusals. It answers
/// the pages of the same origin only, since it does not know the
/// `allowedOrigins` of the route: a page of another origin gets the 403
/// of the handshake and never reads the kind of the refusal. A request
/// that is no upgrade, and a response that is no refusal, pass as they
/// are. The generated server puts it right inside `requestScope`.
///
/// ```dart
/// const Pipeline()
///     .addMiddleware(requestScope())
///     .addMiddleware(refusedSocketOpenings())
///     .addHandler(routes());
/// ```
@internal
Middleware refusedSocketOpenings() =>
    (handler) => (context) async {
      if (context.request.headers['upgrade']?.toLowerCase() != 'websocket') {
        return handler(context);
      }
      final Response response;
      try {
        response = await handler(context);
      } on Refusal catch (refusal) {
        return _closeRefused(
          context,
          status: refusal.kind.statusCode,
          message: refusal.message,
        );
      }
      final type = response.headers['content-type']?.toString() ?? '';
      if (response.statusCode < 400 || !type.startsWith('application/json')) {
        return response;
      }
      final text = await response.body();
      final Object? json;
      try {
        json = jsonDecode(text);
      } on FormatException {
        return response.copyWith(body: text);
      }
      return switch (json) {
        {'error': {'message': final String message}} => _closeRefused(
          context,
          status: response.statusCode,
          message: message,
        ),
        _ => response.copyWith(body: text),
      };
    };
