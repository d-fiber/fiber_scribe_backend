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

import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/backoff.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// A turn of a [PollingLoop]: does one round of work, and answers how long
/// to wait before the next one.
typedef PollingTurn = Future<Duration> Function();

/// A loop that runs a turn again and again on this instance, until it is
/// stopped.
///
/// The consumer of a queue, the publisher of delayed jobs and the
/// relay of the outbox all poll something, Valkey, a broker or Postgres, and
/// all must survive that thing being down for a while: not stop, not spin
/// on the error, not write a warning every half second.
///
/// It runs its turn, waits what the turn answered, and runs it again.
/// A turn that throws waits [pause], doubled at each failure that follows
/// up to [maxPause]; the first failure is logged with [failure], as a
/// warning for an [Exception] and as an error with its trace for anything
/// else, which is a fault in the turn; the first success after failures is
/// logged as information with [recovery]. Nothing a turn throws stops the
/// loop, and the loop hands control back to the event loop between two
/// turns even when a turn answers no wait, so a turn that completes without
/// waiting on anything cannot starve the rest of the isolate. [stop] lets
/// the turn in progress finish but cuts the wait short: a loop backing off
/// for thirty seconds while its service is down would otherwise hold the
/// shutdown of the server that long, past the grace a platform gives it.
/// A [start] right after a [stop] goes on with the same loop rather than
/// starting a second one.
///
/// A caller builds one per thing to poll, and starts it with the lifecycle.
///
/// ```dart
/// final loop = PollingLoop(
///   failure: 'delayed jobs not promoted',
///   recovery: 'delayed jobs promoted again',
///   turn: () async {
///     await delayed.promote();
///     return const Duration(milliseconds: 500);
///   },
/// );
/// loop.start();
/// ```
final class PollingLoop {
  /// A loop running [turn], logging [failure] and [recovery] with [fields].
  PollingLoop({
    required this.failure,
    required this.recovery,
    required PollingTurn turn,
    this.fields = const {},
  }) : _turn = turn;

  /// The wait after a first failed turn.
  static const Duration pause = Duration(milliseconds: 500);

  /// The longest wait between two failed turns.
  static const Duration maxPause = Duration(seconds: 30);

  /// The doubling wait from [pause] up to [maxPause].
  static const Backoff _backoff = Backoff(pause, max: maxPause);

  /// The message logged at the first failure of a series, as a warning or
  /// as an error by what the turn threw.
  final String failure;

  /// The information written at the first success after failures.
  final String recovery;

  /// The fields both lines carry, such as the queue concerned.
  final Map<String, Object?> fields;

  /// The round of work, which answers the wait before the next one.
  final PollingTurn _turn;

  /// Completed when the loop has left its last turn after [stop].
  Completer<void>? _stopped;

  /// Whether the loop runs, which [running] reads.
  bool _running = false;

  /// Whether [_loop] is still turning, which outlives [_running] while the
  /// last turn after [stop] ends.
  bool _alive = false;

  /// The wait between two turns in progress, which [stop] cuts short, or
  /// `null` while a turn runs.
  Completer<void>? _resting;

  /// The timer that ends [_resting].
  Timer? _rest;

  /// Whether the loop runs, from [start] until [stop].
  bool get running => _running;

  /// Starts the loop, unless it runs already.
  void start() {
    if (_running) return;
    _running = true;
    if (_alive) return;
    _stopped = Completer<void>();
    unawaited(_loop());
  }

  /// Stops the loop once its current turn is over, without waiting for the
  /// wait that would follow it.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _wake();
    await _stopped?.future;
  }

  /// Runs turns until [stop], with the waits the class describes.
  Future<void> _loop() async {
    _alive = true;
    var failures = 0;
    try {
      while (_running) {
        Duration wait;
        try {
          wait = await _turn();
          if (failures > 0) _log.info(recovery, fields: fields);
          failures = 0;
        } on Object catch (error, stackTrace) {
          if (failures == 0) {
            _log.failure(failure, fields, error, stackTrace);
          }
          failures++;
          wait = backoff(failures);
        }
        if (_running) await _restFor(wait);
      }
    } finally {
      _alive = false;
      _stopped?.complete();
    }
  }

  /// Waits [wait] before the next turn, or until [_wake] ends the wait.
  Future<void> _restFor(Duration wait) {
    final resting = _resting = Completer<void>();
    _rest = Timer(wait, _wake);
    return resting.future;
  }

  /// Ends the wait between two turns, if there is one.
  void _wake() {
    _rest?.cancel();
    _rest = null;
    final resting = _resting;
    _resting = null;
    if (resting != null && !resting.isCompleted) resting.complete();
  }

  /// The wait after [failures] failed turns in a row: [pause] doubled at
  /// each, up to [maxPause].
  static Duration backoff(int failures) => _backoff.after(failures);
}
