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
import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/http/web_socket/capped_socket.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A handler that upgrades a request to a WebSocket and hands the
/// connection to [onConnection].
///
/// [onConnection] receives the channel to talk on and the subprotocol
/// agreed with the client, one of [protocols], or null when none was.
/// Without [protocols], the handler agrees on `scribe` when the client
/// offers it: a browser that carries its token as the subprotocol
/// `bearer.<token>` offers `scribe` beside it, and refuses an upgrade whose
/// answer names none of the subprotocols it asked for. The token itself
/// is never sent back, since a header of the answer may be written to the
/// log of a proxy.
///
/// The defaults are those of a `Subscription`, so that a raw socket is no
/// weaker than one: a browser cookie rides along with every upgrade, so a
/// page of any site could otherwise open a socket in the name of the user
/// it runs for; a message is gathered whole in memory by dart:io, so a
/// client could otherwise make the server hold a message of any size; and
/// a client that vanishes without closing would otherwise hold its socket
/// until the system notices, which can take hours.
///
/// With [allowedOrigins] null, only the pages of the origin the request
/// was sent to may open a socket ([sameOrigin]); a list lets in its
/// origins alone, compared without case, and `*` in it any origin. A
/// browser whose `Origin` is refused gets 403, and a request without an
/// `Origin`, from a client outside a browser, is let in either way. The
/// server pings the client every [pingInterval], 15 seconds by default,
/// and closes a connection that stops answering. A client message that
/// grows past [maxMessageBytes], 64 KiB by default, closes the connection
/// with code 1009, "message too big", before dart:io gathers it
/// (`CappedSocket`). A request that is not a WebSocket upgrade answers
/// 404, or 400 when the upgrade misses a header. No compression is
/// negotiated, so a frame is the size it declares.
///
/// The handshake is scribe's own, with the checks of `shelf_web_socket` 3.0
/// (method, `Connection`, `Upgrade`, `Sec-WebSocket-Version` 13, HTTP/1.1,
/// `Sec-WebSocket-Key`, origin, subprotocol), since `shelf_web_socket`
/// builds the dart:io socket itself and leaves no place for the bound.
///
/// ```dart
/// final handler = webSocketHandler(
///   (channel, protocol) => channel.stream.listen(channel.sink.add),
///   allowedOrigins: ['https://app.example.com'],
///   maxMessageBytes: 16 * 1024,
/// );
/// ```
Handler webSocketHandler(
  void Function(WebSocketChannel channel, String? protocol) onConnection, {
  Iterable<String>? protocols,
  Iterable<String>? allowedOrigins,
  Duration pingInterval = const Duration(seconds: 15),
  int maxMessageBytes = 64 * 1024,
}) {
  return _upgrader(
    (webSocket, socket, protocol) =>
        onConnection(IOWebSocketChannel(_track(webSocket)), protocol),
    admits: _originRule(allowedOrigins),
    protocols: protocols ?? const {subscriptionProtocol},
    pingInterval: pingInterval,
    maxMessageBytes: maxMessageBytes,
  );
}

/// The handler of a `Subscription`: [webSocketHandler] with the socket that
/// counts what it sends, for the limits of the session that [onConnection]
/// starts.
///
/// [allowedOrigins] follows the rule of [webSocketHandler]: null for the
/// origin the request was sent to alone, a list for its origins, `*` in it
/// for any.
///
/// ```dart
/// final upgrade = subscriptionUpgrade(
///   (webSocket, socket) => session.start(webSocket, socket),
///   allowedOrigins: null,
///   pingInterval: const Duration(seconds: 15),
///   maxMessageBytes: 64 * 1024,
/// );
/// ```
@internal
Handler subscriptionUpgrade(
  void Function(WebSocket webSocket, CappedSocket socket) onConnection, {
  required List<String>? allowedOrigins,
  required Duration pingInterval,
  required int maxMessageBytes,
}) {
  return _upgrader(
    (webSocket, socket, protocol) => onConnection(webSocket, socket),
    admits: _originRule(allowedOrigins),
    protocols: const {subscriptionProtocol},
    pingInterval: pingInterval,
    maxMessageBytes: maxMessageBytes,
  );
}

/// The rule that says whether the `Origin` of a browser may open a socket,
/// for the [allowedOrigins] of [webSocketHandler] or of a `Subscription`:
/// [sameOrigin] when it is null, any origin when it holds `*`, and its
/// origins alone, without case, otherwise.
bool Function(shelf.Request request, String origin) _originRule(
  Iterable<String>? allowedOrigins,
) {
  final origins = allowedOrigins?.map((origin) => origin.toLowerCase()).toSet();
  return switch (origins) {
    null => sameOrigin,
    final listed when listed.contains('*') => _anyOrigin,
    final listed => (request, origin) => listed.contains(origin.toLowerCase()),
  };
}

/// The subprotocol a socket of a `Subscription` agrees on, `scribe`, the only
/// one its upgrade answers, and the one [webSocketHandler] agrees on when
/// it is given no other.
///
/// A client that carries its token as the subprotocol `bearer.<token>`
/// offers `scribe` beside it, and the server picks `scribe`, so the token is
/// never sent back; a client that offers none opens all the same.
@internal
const subscriptionProtocol = 'scribe';

/// Whether [origin], the `Origin` a browser sent with [request], is the
/// origin the request was sent to: the same scheme, host and port.
///
/// The host is the one of `X-Forwarded-Host`, or of `Host`, and the scheme
/// the one of `X-Forwarded-Proto`, or the one the server was reached
/// with, so that a server behind a proxy that ends TLS compares the
/// origin the browser saw. A page cannot set those headers on the request
/// of a WebSocket, so a page of another site cannot pass for this one;
/// a client outside a browser could, but it sends any `Origin` it likes
/// anyway, and the check is there for the cookies of a browser. A port
/// written as the default of its scheme, 443 for `https` and 80 for
/// `http`, is the same as no port, as a browser leaves it out. The origin
/// `null` of a sandboxed page or a file is never the same.
///
/// ```dart
/// // Host: app.example.com, X-Forwarded-Proto: https
/// sameOrigin(request, 'https://app.example.com'); // true
/// sameOrigin(request, 'http://app.example.com'); // false
/// ```
@internal
bool sameOrigin(shelf.Request request, String origin) {
  final page = Uri.tryParse(origin.trim());
  if (page == null || !page.hasScheme || page.host.isEmpty) return false;
  final scheme =
      _firstOf(request.headers['x-forwarded-proto']) ??
      request.requestedUri.scheme;
  final host =
      _firstOf(request.headers['x-forwarded-host']) ??
      request.headers['host'] ??
      '';
  final served = Uri.tryParse('${scheme.toLowerCase()}://$host');
  if (served == null || served.host.isEmpty) return false;
  return page.scheme == served.scheme &&
      page.host == served.host &&
      page.port == served.port;
}

/// The first of the comma-separated values of a forwarded header, the one
/// the proxy nearest the client wrote, or null when the header is absent.
String? _firstOf(String? header) {
  if (header == null) return null;
  final comma = header.indexOf(',');
  final first = (comma < 0 ? header : header.substring(0, comma)).trim();
  return first.isEmpty ? null : first;
}

/// The rule of a handler whose allowed origins hold `*`, which lets every
/// origin in.
bool _anyOrigin(shelf.Request request, String origin) => true;

/// The handler that upgrades a request to a WebSocket and hands it to
/// [onConnection], with the socket that bounds its messages to
/// [maxMessageBytes]; [admits] says whether the `Origin` of a browser may
/// open it.
///
/// It holds the handshake both [webSocketHandler] and
/// [subscriptionUpgrade] answer with, which [webSocketHandler] describes.
Handler _upgrader(
  void Function(WebSocket webSocket, CappedSocket socket, String? protocol)
  onConnection, {
  required bool Function(shelf.Request request, String origin) admits,
  required Iterable<String>? protocols,
  required Duration pingInterval,
  required int maxMessageBytes,
}) {
  final offered = protocols?.toSet();
  return fromShelfHandler((request) {
    if (request.method != HttpMethod.get.value) return _notFound();
    final connection = request.headers['connection'];
    if (connection == null ||
        !connection
            .toLowerCase()
            .split(',')
            .map((token) => token.trim())
            .contains('upgrade')) {
      return _notFound();
    }
    if (request.headers['upgrade']?.toLowerCase() != 'websocket') {
      return _notFound();
    }
    final version = request.headers['sec-websocket-version'];
    if (version == null) {
      return _badRequest('missing Sec-WebSocket-Version header.');
    }
    if (version != '13') return _notFound();
    if (request.protocolVersion != '1.1') {
      return _badRequest(
        'unexpected HTTP version "${request.protocolVersion}".',
      );
    }
    final key = request.headers['sec-websocket-key'];
    if (key == null) return _badRequest('missing Sec-WebSocket-Key header.');
    final origin = request.headers['origin'];
    if (origin != null && !admits(request, origin)) {
      return _response(
        403,
        '403 Forbidden',
        'WebSocket upgrade refused: invalid origin "$origin".',
      );
    }
    final protocol = _chooseProtocol(
      request.headers['sec-websocket-protocol'],
      offered,
    );
    request.hijack((channel) {
      final socket = (channel.sink as Socket)
        ..add(
          utf8.encode(
            'HTTP/1.1 101 Switching Protocols\r\n'
            'Upgrade: websocket\r\n'
            'Connection: Upgrade\r\n'
            'Sec-WebSocket-Accept: ${WebSocketChannel.signKey(key)}\r\n'
            '${protocol == null ? '' : 'Sec-WebSocket-Protocol: $protocol\r\n'}'
            '\r\n',
          ),
        );
      late final WebSocket webSocket;
      final capped = CappedSocket(
        socket,
        maxMessageBytes,
        onTooLarge: () => _closeTooLarge(webSocket, socket),
      );
      webSocket = WebSocket.fromUpgradedSocket(
        capped,
        protocol: protocol,
        serverSide: true,
        compression: CompressionOptions.compressionOff,
      )..pingInterval = pingInterval;
      onConnection(webSocket, capped, protocol);
    });
  });
}

/// The WebSockets [webSocketHandler] opened in this isolate that are not
/// closed yet, which [closeWebSockets] closes when the server stops.
///
/// A socket enters when its upgrade is answered and leaves when it is
/// done, so the set holds only live connections; adding and removing cost
/// one hash each, against the handshake and the 101 every socket costs.
final _openSockets = <WebSocket>{};

/// Records [webSocket] in [_openSockets] until it is done, whether it
/// ends cleanly or with an error, and returns it.
WebSocket _track(WebSocket webSocket) {
  _openSockets.add(webSocket);
  webSocket.done.whenComplete(() => _openSockets.remove(webSocket)).ignore();
  return webSocket;
}

/// Closes every WebSocket [webSocketHandler] opened in this isolate and
/// that is still open, with [code] and [reason], and completes once each
/// close is done or failed.
///
/// `closeOnSignal` calls it when the server stops, with the code of
/// `Subscription.goingAwayCode`, so a socket a route opened itself tells
/// its client to connect again elsewhere, like a `Subscription` socket,
/// instead of being cut at exit with 1006. dart:io gives a client that does
/// not answer the close frame five seconds before it drops the connection,
/// so a caller bounds the wait itself.
///
/// ```dart
/// await closeWebSockets(4503, 'going away');
/// ```
@internal
Future<void> closeWebSockets(int code, String reason) async {
  await Future.wait([
    for (final socket in [..._openSockets])
      socket.close(code, reason).then<void>((_) {}, onError: (Object _) {}),
  ]);
}

/// Closes [webSocket] with code 1009, "message too big", then destroys
/// [socket] a second later: the client keeps sending the rest of its
/// message and its own close frame never comes through, so the connection
/// would otherwise wait for the close timeout of dart:io.
void _closeTooLarge(WebSocket webSocket, Socket socket) {
  unawaited(webSocket.close(WebSocketStatus.messageTooBig, 'message too big'));
  Timer(const Duration(seconds: 1), socket.destroy);
}

/// The first of the subprotocols [requested] that the server [offered],
/// or null.
String? _chooseProtocol(String? requested, Set<String>? offered) {
  if (requested == null || offered == null) return null;
  for (final protocol in requested.split(',')) {
    if (offered.contains(protocol.trim())) return protocol.trim();
  }
  return null;
}

/// The 404 of a request that is not a WebSocket upgrade.
shelf.Response _notFound() => _response(
  404,
  '404 Not Found',
  'Only WebSocket connections are supported.',
);

/// The 400 of an upgrade that misses something, saying [message].
shelf.Response _badRequest(String message) => _response(
  400,
  '400 Bad Request',
  'Invalid WebSocket upgrade request: $message',
);

/// A response of [status] whose HTML page shows [title] and [message],
/// both escaped.
shelf.Response _response(int status, String title, String message) {
  final page = htmlEscape.convert(title);
  return shelf.Response(
    status,
    body:
        '<!doctype html><html><head><title>$page</title></head>'
        ' <body><h1>$page</h1><p>${htmlEscape.convert(message)}</p></body></html>',
    headers: {'content-type': 'text/html'},
  );
}
