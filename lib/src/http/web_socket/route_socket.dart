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

/// The WebSocket a route opened, whichever server carries it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:engine/engine.dart' as engine;
import 'package:meta/meta.dart';
import 'package:scribe/src/http/web_socket/capped_socket.dart';

/// A WebSocket open with one client: the messages it sends, what the route
/// sends back, and the close of either side.
///
/// A route reaches it through `webSocketHandler`, and a `Subscription`
/// keeps one for each of its clients. It is the same type whichever server
/// carries the connection, shelf_io, where it wraps the `WebSocket` of
/// dart:io over the hijacked connection, or the engine of `scribe/core/`
/// with `SCRIBE_ENGINE=1`, where it wraps the socket the engine accepted:
/// a route written against it runs on both, and depends on neither.
///
/// The bounds of the opening hold on both: the ping that drops a client
/// gone without closing, and the largest message, past which the socket
/// closes with 1009, "message too big", before the server holds the
/// message. Sending never waits: on shelf_io, what the client has not
/// taken waits in the memory of the server; on the engine, at most 1024
/// messages wait, past which the socket closes with 4408, the code of a
/// client that reads too slowly, rather than drop a message without a
/// word.
///
/// ```dart
/// final handler = webSocketHandler((socket) {
///   socket.messages.listen(socket.send);
///   socket.done.then((_) => print('closed'));
/// });
/// ```
sealed class RouteSocket {
  /// A socket that agreed on [protocol] with its client.
  RouteSocket._(this.protocol);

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
  Stream<Object> get messages;

  /// Completes once the socket is closed, by either side or by a broken
  /// connection.
  Future<void> get done;

  /// Sends [message] to the client: a [String] as a text message, a list
  /// of bytes as a binary one.
  ///
  /// Nothing is sent once the socket closed. Throws an [ArgumentError] for
  /// any other value.
  void send(Object message);

  /// Closes the socket with [code] and [reason], or, without a [code], with
  /// the close the client sent, 1000 when it sent none; completes once the
  /// client answered or the connection was dropped.
  ///
  /// [code] is 1000 or a code of the range 3000 to 4999 that the protocol
  /// leaves to applications, and [reason] is cut to the 123 bytes a close
  /// frame holds by the server that sends it.
  Future<void> close([int? code, String? reason]);

  /// Sends [text], the UTF-8 bytes of a text message encoded once for all
  /// the sockets that send it; false, and nothing sent, when the bytes
  /// waiting for the client would pass the bound this socket was opened
  /// with, which the caller answers by closing it.
  @internal
  bool sendUtf8Text(List<int> text);

  /// Drops the connection without waiting for the client to answer a close,
  /// for a client that does not read; on the engine, which drops it itself
  /// once its close wait is over, it does nothing.
  @internal
  void destroy();
}

/// The [RouteSocket] of [webSocket], the `WebSocket` of dart:io over
/// [wire], the hijacked connection, which agreed on [protocol].
///
/// [maxBufferedBytes], when given, bounds the bytes [RouteSocket.sendUtf8Text]
/// hands over that the connection has not taken yet ([CappedSocket.sentBytes]).
///
/// ```dart
/// final socket = ioRouteSocket(webSocket, capped, 'scribe', maxBufferedBytes: 1 << 20);
/// ```
@internal
RouteSocket ioRouteSocket(
  WebSocket webSocket,
  CappedSocket wire,
  String? protocol, {
  int? maxBufferedBytes,
}) => _IoRouteSocket(webSocket, wire, protocol, maxBufferedBytes);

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
    _EngineRouteSocket(socket, protocol);

/// A [RouteSocket] carried by the `WebSocket` of dart:io, under shelf_io.
final class _IoRouteSocket extends RouteSocket {
  /// The socket of [_webSocket] over [_wire], within [_maxBufferedBytes].
  _IoRouteSocket(
    this._webSocket,
    this._wire,
    String? protocol,
    this._maxBufferedBytes,
  ) : super._(protocol) {
    _webSocket.done.whenComplete(() => _closed = true).ignore();
  }

  /// Whether this side closed the socket or the socket is done, after
  /// which dart:io refuses what is added.
  var _closed = false;

  /// The WebSocket of dart:io.
  final WebSocket _webSocket;

  /// The connection under [_webSocket], which counts what it took.
  final CappedSocket _wire;

  /// The most bytes handed over and not taken, or null for no bound.
  final int? _maxBufferedBytes;

  /// The payload bytes handed to [_webSocket] by [sendUtf8Text] so far.
  var _handed = 0;

  @override
  Stream<Object> get messages => _webSocket.cast<Object>();

  @override
  Future<void> get done => _webSocket.done;

  @override
  void send(Object message) {
    if (message is! String && message is! List<int>) {
      throw ArgumentError.value(message, 'message', 'text or bytes');
    }
    if (!_closed) _webSocket.add(message);
  }

  @override
  Future<void> close([int? code, String? reason]) {
    _closed = true;
    return _webSocket.close(code, reason);
  }

  @override
  bool sendUtf8Text(List<int> text) {
    _handed += text.length;
    final max = _maxBufferedBytes;
    if (max != null && _handed - _wire.sentBytes > max) return false;
    if (!_closed) _webSocket.addUtf8Text(text);
    return true;
  }

  @override
  void destroy() => _wire.destroy();
}

/// A [RouteSocket] carried by the engine of `scribe/core/`.
final class _EngineRouteSocket extends RouteSocket {
  /// The socket of [_socket].
  _EngineRouteSocket(this._socket, String? protocol) : super._(protocol);

  /// The socket the engine accepted.
  final engine.EngineSocket _socket;

  @override
  Stream<Object> get messages => _socket.messages;

  @override
  Future<void> get done => _socket.done;

  @override
  void send(Object message) {
    if (message is! String && message is! List<int>) {
      throw ArgumentError.value(message, 'message', 'text or bytes');
    }
    if (_socket.send(message) == engine.EngineStatus.full) {
      _socket.close(RouteSocket._slowReaderCode, 'too slow');
    }
  }

  @override
  Future<void> close([int? code, String? reason]) {
    _socket.close(code ?? 1000, reason ?? '');
    return done;
  }

  @override
  bool sendUtf8Text(List<int> text) =>
      _socket.sendUtf8Text(
        text is Uint8List ? text : Uint8List.fromList(text),
      ) !=
      engine.EngineStatus.full;

  @override
  void destroy() {}
}
