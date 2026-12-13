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

/// The clean stop of a deployed server: on a signal, the requests in
/// flight finish and every service closes, in the order their last users
/// need.
library;

import 'dart:async';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/sms/sms_capability.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/http/web_socket/upgrade.dart';
import 'package:scribe/src/process/metrics/metrics.dart';

/// Waits for SIGTERM or SIGINT, then shuts [server] down without cutting
/// what is in flight, and completes once it is down.
///
/// Cloud Run, ECS and `docker stop` send SIGTERM on every deploy and scale-in;
/// a server that dies on it resets every request in flight and every
/// WebSocket closes with 1006. On the signal, [shutDown] closes the server,
/// its sockets and every service of this isolate, in the order it
/// describes, within [grace], eight seconds, under the ten Cloud Run waits
/// before it kills the process. On Windows, where SIGTERM cannot be
/// watched, only SIGINT is.
///
/// It does not end the process: the generated production server calls
/// `exit(0)` once it completes. The development server does not call it,
/// since `scribe dev` restarts its server with SIGTERM and should not wait.
///
/// ```dart
/// final server = await serve(handler, InternetAddress.anyIPv6, 8080);
/// await closeOnSignal(server);
/// exit(0);
/// ```
Future<void> closeOnSignal(
  HttpServer server, {
  Duration grace = const Duration(seconds: 8),
}) async {
  await signalled();
  await shutDown(server, grace: grace);
}

/// Completes at the first SIGTERM or SIGINT the process receives, SIGINT
/// alone on Windows, and stops watching them.
///
/// Watching a signal replaces its default action for the whole process,
/// which would otherwise end at once. The watch starts when it is called,
/// before it returns, so a caller that calls it before announcing it
/// listens loses no signal sent right after. A server of several isolates
/// watches from its first isolate only, which then tells the others to
/// stop.
///
/// ```dart
/// await signalled();
/// await shutDown(server);
/// ```
@internal
Future<void> signalled() async {
  final signalled = Completer<void>();
  final watches = [
    for (final signal in [
      ProcessSignal.sigint,
      if (!Platform.isWindows) ProcessSignal.sigterm,
    ])
      signal.watch().listen((_) {
        if (!signalled.isCompleted) signalled.complete();
      }),
  ];
  await signalled.future;
  for (final watch in watches) {
    await watch.cancel();
  }
}

/// Shuts [server] and the services of this isolate down without cutting
/// what is in flight, and completes once they are down.
///
/// The server stops accepting connections, the realtime bus closes, so
/// every `Subscription` socket closes with `Subscription.goingAwayCode`,
/// 4503, and its client connects again elsewhere, and every other socket
/// `webSocketHandler` opened closes with the same code. The requests in
/// flight have [grace] to finish, and the sockets the same time to finish
/// their close; whatever is left is then cut. The loop of the crons stops
/// at once, its tries ending in the same time, then the consumers of the
/// queues stop once the jobs they run end, which a cron may still push to,
/// then the connections of the mail and of the storage, which their last
/// jobs may still use, and the database and Valkey are closed, each only
/// when it was open.
///
/// Every isolate of a production server runs it on its own services,
/// since each holds its own; [closeOnSignal] runs it in a server of one.
///
/// ```dart
/// await shutDown(server, grace: const Duration(seconds: 8));
/// ```
@internal
Future<void> shutDown(
  HttpServer server, {
  Duration grace = const Duration(seconds: 8),
}) async {
  unawaited(server.close());
  final crons = CronCapability.close();
  await RealtimeBus.closeCurrent();
  final sockets = closeWebSockets(Subscription.goingAwayCode, 'going away');
  final deadline = DateTime.now().add(grace);
  while (server.connectionsInfo().active > 0 &&
      DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  await server.close(force: true);
  final left = deadline.difference(DateTime.now());
  await sockets.timeout(
    left.isNegative ? Duration.zero : left,
    onTimeout: () {},
  );
  await crons;
  await closeServices();
}

/// Closes the services of this isolate, in the order their last users
/// need: the loop of the crons, the consumers of the queues once the jobs
/// they run end, the mail, the SMS and the storage, which those jobs may
/// still use,
/// the clients that fetch the keys of Google and Apple for `auth`, then the
/// database and Valkey, each only when it was open, and last the port of
/// the metrics hub, which would otherwise keep the isolate alive.
///
/// [shutDown] calls it once the server is down; an isolate of a production
/// server that opened its services but could not listen calls it alone.
///
/// ```dart
/// await closeServices();
/// ```
@internal
Future<void> closeServices() async {
  await CronCapability.close();
  await QueueCapability.close();
  await SmtpCapability.close();
  SmsCapability.close();
  await BucketCapability.close();
  AuthCapability.close();
  await DatabaseCapability.close();
  await Valkey.close();
  Metrics.appended = null;
}
