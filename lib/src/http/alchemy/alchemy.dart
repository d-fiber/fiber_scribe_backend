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

import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../messages/method.dart';
import '../routing/pipeline.dart';
import '../runtime.dart';
import '../web_socket/route_socket.dart';
import '../web_socket/upgrade.dart';

/// The path under which `scribe dev` serves alchemy, `/_alchemy`, which
/// no route of a project answers, in development as in production.
///
/// Alchemy answers in front of the routes under `scribe dev`, so a route
/// that took this path would answer only once deployed, and differently
/// from what its developer saw. The server keeps it in the table of the
/// engine in both modes, ahead of every route of the project, so a route
/// with a parameter at the root, such as `backend/lib/[id].dart`, never answers
/// it, and it answers 404 in production; `scribe build` refuses a route
/// file whose path is this one or below it.
const alchemyPath = '/_alchemy';

/// [project], with alchemy served under [alchemyPath] in front of it, to
/// the machine that runs the server only.
///
/// Alchemy is the development tool of scribe, a Flutter web site whose
/// sources live in `alchemy` of the scribe repository and whose compiled
/// files live beside them, in `alchemy/site/compiled/`, which `scribe dev`
/// gives as [site]; the runtime serves that one folder, and this package
/// carries no copy. Serving it from the server of the project puts it on the
/// same origin as the routes it looks at, so it calls them without any
/// cross-origin header. Only the development server mounts it, so a
/// deployed server never answers under [alchemyPath].
///
/// Each developer opens it on their own machine, as the DevTools of
/// Flutter: a request reaches alchemy only when it comes from a loopback
/// address, names the machine in its `Host` header (`localhost`,
/// `127.0.0.1` or `[::1]`, with or without a port), and was not sent by
/// a page of another origin ([_fromThisMachine]). The development server
/// may listen on every address, so the first check keeps another machine
/// of the network out; the second keeps out a web page open in the
/// browser of the developer whose domain resolves to `127.0.0.1`, which
/// would otherwise read alchemy as a page of its own origin; the third
/// keeps out a page of another site or of another port of the machine,
/// which a browser lets send a plain request. Any other request goes to
/// [project] as if alchemy did not exist; the server gives it a [project]
/// that answers 404, so such a request for [alchemyPath] reaches no route.
///
/// Every request alchemy accepts whose path is [alchemyPath] or below it
/// gets the file of [site] at the rest of the path, `index.html` for the
/// path itself ([_siteFiles]); a path with no file there goes on to
/// [project]. Without [site], or when it is no folder, [project] is
/// returned as it is.
///
/// The site reads and writes the variables of the project through the API
/// of `scribe_cli`, which knows the project on the disk; `scribe dev`
/// serves that API on [api], a port of the loopback address, and each
/// request under `/_alchemy/api/` is passed to it as it came, without its
/// `Host` and the headers of a proxy ([_notForwarded]), its answer sent
/// back as it left. A WebSocket upgrade under it, such as `GET watch`, the
/// changes of the project, opens a socket to the API and passes each
/// message both ways ([_relaySocket]). Without [api], those requests
/// answer 503, and the site says to run `scribe alchemy`.
///
/// ```dart
/// final handler = withAlchemy(
///   server.handler,
///   api: 49152,
///   site: '/scribe/alchemy/site/compiled',
/// );
/// // GET http://localhost:8080/_alchemy/ answers the page of alchemy
/// // GET http://192.168.1.20:8080/_alchemy/ goes to the project
/// ```
Handler withAlchemy(Handler project, {int? api, String? site}) {
  if (site == null || !Directory(site).existsSync()) return project;
  final toApi = mountedAt(
    '$alchemyPath/api',
    (context) => _isUpgrade(context.request) ? _relaySocket(context, api) : _forward(context.request, api),
  );
  final toSite = mountedAt(alchemyPath, _siteFiles(site));
  Future<Response> withSite(RequestContext context) async {
    for (final handler in [toApi, toSite]) {
      final response = await handler(context);
      if (!_fallsThrough(response)) return response;
    }
    return project(context);
  }

  return (context) => _fromThisMachine(context.request) ? withSite(context) : project(context);
}

/// A handler that answers a `GET` or a `HEAD` with the file of [root] at
/// the path of the request below its mount, `index.html` for a folder
/// that holds one, with its type, and 404 for any other request.
///
/// The files are the compiled site, which does not change while the
/// server runs, so they are listed once, here: a request
/// names a file only when it is one of the list, so `..`, an encoded
/// slash or a NUL never reach the disk, and a path outside the folder
/// cannot be asked for.
///
/// ```dart
/// final files = _siteFiles('/path/to/site');
/// // GET main.dart.js answers the file, with text/javascript
/// ```
Handler _siteFiles(String root) {
  final files = <String, File>{};
  for (final entity in Directory(root).listSync(recursive: true)) {
    if (entity is! File) continue;
    final segments = p.split(p.relative(entity.path, from: root));
    files[segments.join('/')] = entity;
    if (segments.last == 'index.html') {
      final folder = segments.sublist(0, segments.length - 1).join('/');
      files[folder] = entity;
      if (folder.isNotEmpty) files['$folder/'] = entity;
    }
  }
  return (context) {
    final request = context.request;
    final file = files[request.url.pathSegments.join('/')];
    if (file == null || (request.method != HttpMethod.get && request.method != HttpMethod.head)) {
      return missingAnswer;
    }
    return Response.stream(
      body: file.openRead(),
      headers: {
        HttpHeaders.contentTypeHeader: lookupMimeType(file.path) ?? 'application/octet-stream',
        HttpHeaders.contentLengthHeader: '${file.lengthSync()}',
      },
    );
  };
}

/// The `Host` headers a request for alchemy may carry, the names of the
/// machine itself with or without a port, in any case.
final _localHost = RegExp(
  r'^(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]{1,5})?$',
  caseSensitive: false,
);

/// The values of `Sec-Fetch-Site` a request for alchemy may carry: a
/// request of its own page, or one the developer typed or opened from a
/// bookmark.
const _ownFetches = {'same-origin', 'none'};

/// Whether [request] comes from a loopback address, names this machine in
/// its `Host` header, and was not sent by a page of another origin.
///
/// The header is read as the client wrote it, never through
/// [Request.uri]: dart:io builds the host of that address from
/// `X-Forwarded-Host` before `Host`, so a page of `evil.example` that
/// resolves to `127.0.0.1` and adds `X-Forwarded-Host: localhost` would
/// pass for the machine. A browser writes `Origin` on every request a page
/// sends but a plain `GET` of its own origin, and `Sec-Fetch-Site` on
/// every request; either one that names another origin, another port of
/// the machine included, keeps the request out, while a client that
/// sends neither, `curl` say, is let in on the first two checks alone.
///
/// ```dart
/// // GET http://localhost:8080/ from the same machine
/// _fromThisMachine(request); // true
/// // the same, with Origin: http://localhost:3000
/// _fromThisMachine(request); // false
/// ```
bool _fromThisMachine(Request request) {
  final headers = request.headers;
  final host = headers['host'];
  if (host == null || !_localHost.hasMatch(host)) return false;
  if (headers['sec-fetch-site'] case final site? when !_ownFetches.contains(site)) {
    return false;
  }
  if (headers['origin'] case final origin? when origin.toLowerCase() != 'http://${host.toLowerCase()}') {
    return false;
  }
  return request.connectionInfo.remoteAddress.isLoopback;
}

/// Whether [name], a request header, is one [_forward] keeps from the API
/// of `scribe_cli`: `Host`, which names the server of the project rather
/// than the API, and the headers of a proxy, which a client writes as it
/// likes and the API must not read as the address of the request.
bool _notForwarded(String name) {
  final lower = name.toLowerCase();
  return lower == HttpHeaders.hostHeader || lower == 'forwarded' || lower.startsWith('x-forwarded-');
}

/// Whether [request] asks to open a WebSocket, `Upgrade: websocket`.
bool _isUpgrade(Request request) => request.headers['upgrade']?.toLowerCase() == 'websocket';

/// The WebSocket of [context] relayed to the same path of the API of
/// `scribe_cli` on [port] of the loopback address, or 503 when there is no
/// such API.
///
/// The socket of the page opens as any socket of the server, from a page
/// of its own origin ([webSocketHandler]), after [_fromThisMachine]; the
/// relay then opens one to the API with the header of the API,
/// `x-scribe-alchemy: 1`, which the page could not send itself, since a
/// browser opens a WebSocket without a header of its own. Each message
/// passes on as it comes, both ways, and either side that closes closes
/// the other with its code: the API closing with 4500, a route that
/// failed, reaches the page as 4500. An API that does not answer closes
/// the socket of the page with 1011.
Future<Response> _relaySocket(RequestContext context, int? port) async {
  if (port == null) {
    return Response(
      statusCode: HttpStatus.serviceUnavailable,
      body: 'Run `scribe alchemy` to edit the project.',
    );
  }
  final target = context.request.uri.replace(
    scheme: 'ws',
    host: '127.0.0.1',
    port: port,
  );
  return webSocketHandler((page) => _relay(page, target))(context);
}

/// Passes each message of [page] to a socket opened on [target], the API,
/// and each of its messages back, until either side closes.
Future<void> _relay(RouteSocket page, Uri target) async {
  final WebSocket api;
  try {
    api = await WebSocket.connect(
      '$target',
      headers: {'x-scribe-alchemy': '1'},
    );
  } on Object {
    await page.close(1011, 'The alchemy API of scribe dev did not answer.');
    return;
  }
  final fromApi = api.listen(
    (message) => page.send(message as Object),
    onDone: () => page.close(_sendable(api.closeCode), api.closeReason ?? ''),
    onError: (Object _) => page.close(1011),
  );
  await for (final message in page.messages) {
    api.add(message);
  }
  await api.close(1000);
  await fromApi.cancel();
}

/// The close [code] of the API as a code a socket may send: 1000 for none,
/// or for 1005 and 1006, which say that a socket closed without one and
/// that no peer may send.
int _sendable(int? code) => switch (code) {
  null || 1005 || 1006 => 1000,
  final code => code,
};

/// The answer the API of `scribe_cli` on [port] of the loopback address
/// gives to [request], or 503 when there is no such API.
///
/// The body passes on as it comes, without being held whole; an API that
/// leaves in the middle ends the body rather than failing the route. A
/// WebSocket such as `GET watch` never comes here: [_relaySocket] takes
/// it. The client is closed at once, which lets the open answer finish.
Future<Response> _forward(Request request, int? port) async {
  if (port == null) {
    return Response(
      statusCode: HttpStatus.serviceUnavailable,
      body: 'Run `scribe alchemy` to edit the project.',
    );
  }
  final client = HttpClient();
  try {
    final forwarded = await client.openUrl(
      request.method.value,
      request.uri.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
    for (final MapEntry(:key, :value) in request.headers.entries) {
      if (!_notForwarded(key)) forwarded.headers.set(key, value);
    }
    await forwarded.addStream(request.bytes());
    final answer = await forwarded.close();
    return Response.stream(
      statusCode: answer.statusCode,
      body: answer.handleError((Object _) {}),
      headers: {
        if (answer.headers.contentType case final type?) HttpHeaders.contentTypeHeader: '$type',
        if (answer.headers.value(HttpHeaders.cacheControlHeader) case final cache?)
          HttpHeaders.cacheControlHeader: cache,
      },
    );
  } on SocketException {
    return Response(
      statusCode: HttpStatus.badGateway,
      body: 'The alchemy API of scribe dev did not answer.',
    );
  } finally {
    client.close();
  }
}

/// Whether [response] leaves the request to the next handler: a 404 or a
/// 405, which alchemy answers for a path or a method it does not serve.
bool _fallsThrough(Response response) => response.statusCode == 404 || response.statusCode == 405;
