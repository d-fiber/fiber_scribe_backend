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
import 'dart:io';
import 'dart:isolate';

import 'package:fiber_scribe_services/backend.dart';
import 'package:meta/meta.dart';

import 'scribe_server.dart';
import 'server_boot.dart';
import 'server_mode.dart';
import 'shutdown.dart';

/// The log of the isolates of a server, whose lines carry the scope
/// `server`.
const _log = Logger('server');

/// An isolate of a production server other than the first, seen from the
/// first: started by [spawn], stopped by [stop].
///
/// It reports on one port: the port it takes its stop on once it serves,
/// an error it did not catch, and its end. An error before it serves
/// fails [spawn]; an end that [stop] did not ask for ends the process with
/// 1, so the platform starts a new one rather than leave a server serving
/// on fewer cores than it was given.
///
/// ```dart
/// final other = await ServerIsolate.spawn(
///   server,
///   8080,
///   isolates: 4,
///   engineAddress: listening.engineAddress,
/// );
/// await other.stop();
/// ```
@internal
final class ServerIsolate {
  /// An isolate not started yet.
  ServerIsolate._();

  /// Starts an isolate that opens the services of [server] for a server of
  /// [isolates] isolates and attaches to the engine at [engineAddress], which
  /// serves [port], and completes once it serves.
  ///
  /// Throws the error the isolate stopped on, as a [RemoteError], when it
  /// does not get to serve.
  static Future<ServerIsolate> spawn(
    ScribeServer server,
    int port, {
    required int isolates,
    required int engineAddress,
  }) async {
    final other = ServerIsolate._();
    other._events.listen(other._receive);
    final events = other._events.sendPort;
    await Isolate.spawn(
      _serveIsolate,
      _IsolateStart(server, port: port, isolates: isolates, events: events, engineAddress: engineAddress),
      onError: events,
      onExit: events,
      debugName: 'server',
    );
    other._commands = await other._serving.future;
    return other;
  }

  /// The port the isolate reports on.
  final _events = ReceivePort();

  /// Completes with the port the isolate takes its stop on, once it
  /// serves, or with the error it stopped on before.
  final _serving = Completer<SendPort>();

  /// Completes when the isolate has ended.
  final _ended = Completer<void>();

  /// The port the isolate takes its stop on.
  late final SendPort _commands;

  /// Whether [stop] was called, so that the end of the isolate is expected.
  var _stopping = false;

  /// Tells the isolate to shut down, and completes once it has ended.
  Future<void> stop() {
    _stopping = true;
    _commands.send(null);
    return _ended.future;
  }

  /// Takes one report of the isolate: its port once it serves, an error as
  /// a list of its text and its stack, or null at its end.
  void _receive(Object? message) {
    switch (message) {
      case final SendPort commands:
        _serving.complete(commands);
      case [final String error, final String stack]:
        final failure = RemoteError(error, stack);
        if (!_serving.isCompleted) {
          _serving.completeError(failure, failure.stackTrace);
        } else {
          _log.error(
            'an isolate of the server failed',
            error: failure,
            stackTrace: failure.stackTrace,
          );
        }
      case null:
        _events.close();
        _ended.complete();
        if (!_serving.isCompleted) {
          _serving.completeError(
            StateError('an isolate of the server ended before it served'),
          );
        } else if (!_stopping) {
          _log.error('an isolate of the server ended, so the process ends');
          exit(1);
        }
    }
  }
}

/// The body of an isolate [ServerIsolate.spawn] starts: it opens the
/// services of the server for itself, attaches to the engine of the first
/// isolate, whose address is [_IsolateStart.engineAddress], so that a scrape
/// that lands here ends with the metrics of the engine too, sends the port
/// it takes its stop on through [_IsolateStart.events], and on the
/// stop shuts down as the first isolate does, then ends.
///
/// The environment is read again, from the variables of the process and
/// the file the server was built with, so it is the same as the first
/// isolate's.
Future<void> _serveIsolate(_IsolateStart start) async {
  final server = start.server;
  final port = start.port;
  final isolates = start.isolates;
  final events = start.events;
  final engineAddress = start.engineAddress;
  const mode = ProductionMode();
  final boot = ServerBoot(server);
  final environment = boot.openEnvironment();
  await boot.open(environment, mode.address, port, isolates: isolates);
  final serving = boot.attach(engineAddress, mode.address, port);
  Metrics.appended = serving.metrics;
  final commands = ReceivePort();
  events.send(commands.sendPort);
  await commands.first;
  await shutDown(serving);
  Isolate.exit();
}

/// What [ServerIsolate.spawn] hands the isolate it starts, sent across the
/// isolate boundary as one message.
final class _IsolateStart {
  const _IsolateStart(
    this.server, {
    required this.port,
    required this.isolates,
    required this.events,
    required this.engineAddress,
  });

  /// The server the isolate serves.
  final ScribeServer server;

  /// The port the server listens on.
  final int port;

  /// How many isolates serve the server in all.
  final int isolates;

  /// The port the isolate reports on.
  final SendPort events;

  /// The address of the engine of the first isolate, which this one attaches to.
  final int engineAddress;
}
