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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../support/engine_mode.dart';

void main() {
  test(
    'finishes what is in flight and closes every socket with 4503 on '
    'SIGTERM',
    () async {
      final server = await Process.start('dart', [
        'run',
        'test/src/support/signal_server.dart',
      ]);
      addTearDown(server.kill);
      final lines = server.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .asBroadcastStream();
      final port = int.parse(
        (await lines.firstWhere(
          (line) => line.startsWith('port '),
        )).substring(5),
      );
      final socket = await WebSocket.connect('ws://127.0.0.1:$port/live');
      final closed = socket.drain<void>();
      final raw = await WebSocket.connect('ws://127.0.0.1:$port/raw');
      final rawClosed = raw.drain<void>();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final requests = [
        for (var i = 0; i < 5; i++)
          client
              .get('127.0.0.1', port, '/slow')
              .then((request) => request.close())
              .then((response) => response.statusCode, onError: (_) => -1),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 300));

      server.kill();

      expect(await Future.wait(requests), everyElement(200));
      await closed;
      expect(socket.closeCode, Subscription.goingAwayCode);
      await rawClosed;
      expect(raw.closeCode, Subscription.goingAwayCode);
      expect(await server.exitCode, 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: socketsOnShelfOnly,
  );
}
