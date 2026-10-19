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

/// The WebSocket a route opened, which the engine carries.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:engine/engine.dart' as engine;
import 'package:meta/meta.dart';

/// A WebSocket open with one client: the messages it sends, what the route
/// sends back, and the close of either side.
///
/// A route reaches it through `webSocketHandler`, and a `Subscription`
/// keeps one for each of its clients. It wraps the socket the engine of
/// `scribe/core/` accepted, so a route written against it depends on
/// scribe alone.
///
/// The bounds of the opening hold: the ping that drops a client gone
/// without closing, and the largest message, past which the socket
/// closes with 1009, "message too big", before the server holds the
/// message. Sending never waits: at most 1024 messages wait in the engine,
/// and at most the bytes the socket was opened with, past which the socket
/// closes with 4408, the code of a client that reads too slowly, rather
/// than drop a message without a word. A client that does not answer a
/// close frame is dropped by the engine five seconds later.
///
/// ```dart
/// final handler = webSocketHandler((socket) {
///   socket.messages.listen(socket.send);
///   socket.done.then((_) => print('closed'));
/// });
/// ```
final class RouteSocket {
  /// The socket of [_socket], which agreed on [protocol] with its client.
  RouteSocket._(this._socket, this.protocol);

  /// The socket the engine accepted.
  final engine.EngineSocket _socket;

  /// The subprotocol agreed with the client, such as `scribe`, or null when
  /// none was.
  final String? protocol;

  /// The close code of a socket whose client does not take what the server
  /// sends, 4408, the code `Subscription.slowReaderCode` names.
  static const _slowReaderCode = 4408;

  /// The messages of the client, in the order they came: a [String] for a
  /// text message, a [Uint8List] for a binary one.
  ///
  /// The stream ends when the socket closes, by either side or by a broken
  /// connection; it can be listened to once.
  Stream<Object> get messages => _socket.messages;

  /// Completes once the socket is closed, by either side or by a broken
  /// connection.
  Future<void> get done => _socket.done;

  /// Sends [message] to the client: a [String] as a text message, a list
  /// of bytes as a binary one.
  ///
  /// Nothing is sent once the socket closed, and a client that leaves the
  /// messages waiting past the bound of the engine has its socket closed
  /// with 4408. Throws an [ArgumentError] for any other value.
  void send(Object message) {
    if (message is! String && message is! List<int>) {
      throw ArgumentError.value(message, 'message', 'text or bytes');
    }
    if (_socket.send(message) == engine.EngineStatus.full) {
      _socket.close(_slowReaderCode, 'too slow');
    }
  }

  /// Closes the socket with [code] and [reason], 1000 and no reason
  /// without them; completes once the client answered or the connection
  /// was dropped.
  ///
  /// [code] is 1000 or a code of the range 3000 to 4999 that the protocol
  /// leaves to applications, and [reason] is cut to the 123 bytes a close
  /// frame holds by the engine that sends it.
  Future<void> close([int? code, String? reason]) {
    _socket.close(code ?? 1000, reason ?? '');
    return done;
  }

  /// Sends [text], the UTF-8 bytes of a text message encoded once for all
  /// the sockets that send it; false, and nothing sent, when the bytes
  /// waiting for the client would pass the bound this socket was opened
  /// with, which the caller answers by closing it.
  @internal
  bool sendUtf8Text(List<int> text) =>
      _socket.sendUtf8Text(
        text is Uint8List ? text : Uint8List.fromList(text),
      ) !=
      engine.EngineStatus.full;
}

/// The [RouteSocket] of [socket], the socket the engine accepted, which
/// agreed on [protocol].
///
/// The engine bounds what waits for the client by the `maxQueuedBytes` the
/// socket was accepted with, and says so when a message is sent past it.
///
/// ```dart
/// final socket = engineRouteSocket(request.acceptWebSocket()!, 'scribe');
/// ```
@internal
RouteSocket engineRouteSocket(engine.EngineSocket socket, String? protocol) =>
    RouteSocket._(socket, protocol);

/// What the upgrade of a WebSocket throws once the engine accepted its
/// socket, so that the middleware above the route knows the request
/// answered itself and sends nothing.
///
/// A request that opened a socket has no response to return, and a
/// response would be sent on a connection the socket now carries. Each
/// middleware that wraps the answer of a route, `requestScope()`,
/// `requestLogger()`, a `Subscription`, lets it through untouched, and the
/// server sends nothing for it; one thrown by a request that accepted no
/// socket is answered 500.
///
/// ```dart
/// try {
///   return await handler(context);
/// } on WebSocketAccepted {
///   rethrow;
/// }
/// ```
@internal
final class WebSocketAccepted implements Exception {
  /// The signal of a socket accepted.
  const WebSocketAccepted();
}
