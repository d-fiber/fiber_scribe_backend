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
import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:scribe/src/process/metrics/metrics.dart';
import 'package:scribe/src/process/metrics/metrics_snapshot.dart';

/// The meeting point of the metrics of every isolate of a process, so that
/// whichever isolate is scraped answers for the whole process.
///
/// A production server serves on one isolate per core, all bound to the
/// same port, and the system hands each connection to any of them. Were
/// each isolate to answer with its own [Metrics], every scrape would read
/// a different isolate, and Prometheus would see counters jump up and down
/// as if the server restarted between two scrapes. Labelling each series
/// with its isolate would not help: a scrape still reaches one isolate
/// only.
///
/// The first isolate [open]s the hub and hands its port to each isolate it
/// starts, which [join]s it. [gather], in any isolate, asks the hub, which
/// asks every isolate that joined for its [Metrics.snapshot], waits at most
/// [deadline] for each, and answers their sum ([MetricsSnapshot.merge]).
/// A member that does not answer in time fails the gathering with a
/// [TimeoutException], so a scrape answers 503 rather than a part of the
/// process read as the whole, and is asked again the next time; one that
/// [close]s tells the hub, which stops asking it. An isolate that never
/// joined, such as the only isolate of a development server or of a test,
/// gathers its own metrics alone.
///
/// ```dart
/// final hub = MetricsHub.open(); // in the first isolate
/// MetricsHub.join(hub); // in each isolate it starts
/// final text = (await MetricsHub.gather()).render(); // in any of them
/// ```
abstract final class MetricsHub {
  /// The longest the hub waits for an isolate to send its snapshot, one
  /// second; an isolate that does not answer in time fails that gathering.
  static const Duration deadline = Duration(seconds: 1);

  /// The port of the hub, where [gather] sends its question; null when
  /// this isolate stands alone.
  static SendPort? _hub;

  /// The port this isolate receives on: the questions of [gather] in the
  /// isolate that opened the hub, the requests for its snapshot in the
  /// others.
  static ReceivePort? _inbox;

  /// The ports of the isolates that joined, where the hub asks each for
  /// its snapshot.
  static final List<SendPort> _members = [];

  /// Whether this isolate opened the hub, and so gathers by asking the
  /// members itself.
  static bool _isHub = false;

  /// Opens the hub in this isolate, and returns the port each other
  /// isolate of the process [join]s with.
  ///
  /// A second call returns the hub already open.
  static SendPort open() {
    if (_hub case final hub?) return hub;
    final inbox = ReceivePort('metrics hub')..listen(_receiveAtHub);
    _inbox = inbox;
    _isHub = true;
    return _hub = inbox.sendPort;
  }

  /// Joins the hub whose port [open] returned in another isolate, so that
  /// its gatherings count the metrics of this isolate and [gather] here
  /// asks it.
  static void join(SendPort hub) {
    _inbox?.close();
    final inbox = ReceivePort('metrics member')..listen(_answerSnapshot);
    _inbox = inbox;
    _isHub = false;
    _hub = hub;
    hub.send(inbox.sendPort);
  }

  /// The metrics of every isolate of the process, added up, or those of
  /// this isolate when it stands alone.
  ///
  /// Throws a [TimeoutException] when a member does not answer the hub
  /// within [deadline], or the hub does not answer within twice [deadline],
  /// so that a scrape fails rather than reads a part of the process as if
  /// it were the whole.
  static Future<MetricsSnapshot> gather() async {
    final hub = _hub;
    if (hub == null) return _withAppended(Metrics.snapshot());
    if (_isHub) return _gatherAtHub();
    final reply = ReceivePort('metrics reply');
    try {
      hub.send((reply.sendPort,));
      return switch (await reply.first.timeout(deadline * 2)) {
        final MetricsSnapshot snapshot => snapshot,
        _ => throw TimeoutException('a member of the hub did not answer'),
      };
    } finally {
      reply.close();
    }
  }

  /// What every gathering made in this isolate, at the hub or alone, ends
  /// with: the text of the metrics of the engine this isolate started, read
  /// from it at each gathering, or null for nothing.
  ///
  /// The engine counts the requests it serves for every isolate attached
  /// to it, so its text is read once, where it was started, and the other
  /// isolates receive it with the snapshot of the hub. A source that
  /// throws a [StateError], an engine already stopped, adds nothing.
  ///
  /// ```dart
  /// MetricsHub.appended = server.metrics;
  /// ```
  static String Function()? appended;

  /// [snapshot] followed by the text of [appended], when it gives one.
  static MetricsSnapshot _withAppended(MetricsSnapshot snapshot) {
    final source = appended;
    if (source == null) return snapshot;
    try {
      return MetricsSnapshot(snapshot.families, appended: source());
      // ignore: avoid_catching_errors
    } on StateError {
      return snapshot;
    }
  }

  /// Closes the port of this isolate and forgets the hub and [appended],
  /// so the isolate can end and gathers its own metrics alone
  /// from then on; a member tells the hub it leaves, so that no gathering
  /// waits on it any more.
  static void close() {
    appended = null;
    if (!_isHub && _inbox != null) _hub?.send((_leaving, _inbox!.sendPort));
    _inbox?.close();
    _inbox = null;
    _hub = null;
    _isHub = false;
    _members.clear();
  }

  /// The word a member that [close]s sends the hub with its port.
  static const _leaving = 'leaving';

  /// Takes one message at the hub: the port of an isolate that joins, the
  /// port of one that leaves, or the question of [gather] from another
  /// isolate, a record holding the port to answer on, answered null when a
  /// member did not answer in time.
  static void _receiveAtHub(Object? message) {
    switch (message) {
      case final SendPort member:
        _members.add(member);
      case (_leaving, final SendPort member):
        _members.remove(member);
      case (final SendPort reply,):
        unawaited(
          _gatherAtHub().then(
            reply.send,
            onError: (Object _) => reply.send(null),
          ),
        );
    }
  }

  /// Sends the snapshot of this isolate to the port of [message], the
  /// request of the hub.
  static void _answerSnapshot(Object? message) {
    if (message is SendPort) message.send(Metrics.snapshot());
  }

  /// The snapshot of this isolate and of every member, added up.
  ///
  /// Throws a [TimeoutException] when a member does not answer within
  /// [deadline]: the sum without it would read as counters gone down.
  static Future<MetricsSnapshot> _gatherAtHub() async {
    final answers = await Future.wait([
      for (final member in List.of(_members)) _askMember(member),
    ]);
    if (answers.contains(null)) {
      throw TimeoutException('a member of the hub did not answer', deadline);
    }
    return _withAppended(
      MetricsSnapshot.merge([Metrics.snapshot(), ...answers.nonNulls]),
    );
  }

  /// The snapshot [member] sends back, or null when it does not within
  /// [deadline].
  static Future<MetricsSnapshot?> _askMember(SendPort member) async {
    final reply = ReceivePort('metrics answer');
    try {
      member.send(reply.sendPort);
      return await reply.first.timeout(deadline) as MetricsSnapshot;
    } on TimeoutException {
      return null;
    } finally {
      reply.close();
    }
  }

  /// The number of isolates that joined this hub, for a test.
  @visibleForTesting
  static int get members => _members.length;
}
