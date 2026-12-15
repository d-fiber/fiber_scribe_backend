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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/shared/realtime/realtime_bus.dart';

final class _Slow extends Get<void> {
  @override
  Future<Result<String>> call(RequestContext<void> context) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    return const Ok('done');
  }
}

final class _Live extends Subscription {
  @override
  List<Topic> send(SendContext context) => [Topic('live')];
}

final _raw = webSocketHandler((socket) {
  socket.messages.listen(socket.send);
});

Future<void> main() async {
  RealtimeBus.current = RealtimeBus.memory();
  final table = RouteTable([
    ScribeRoute('/slow', Endpoints([_Slow()])),
    ScribeRoute('/live', Endpoints([_Live()])),
  ]);
  Future<Response> handler(RequestContext context) async =>
      context.request.uri.path == '/raw' ? _raw(context) : table.call(context);
  final server = await serve(handler, InternetAddress.loopbackIPv4, 0);
  stdout.writeln('port ${server.port}');
  await closeOnSignal(server);
  exit(0);
}
