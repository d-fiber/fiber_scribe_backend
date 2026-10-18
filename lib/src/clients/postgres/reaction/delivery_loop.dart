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

part of 'reactions.dart';

/// The loop that delivers the outbox while the server runs.
///
/// A delivery that stopped at its first failure would leave the changes
/// waiting until a restart, and one that retried at once would hammer a
/// database that is down. The loop takes the next batch at once after a
/// full one, waits `Reactions.interval` after a partial one, and after a
/// failure waits twice as long each turn up to `Reactions.maxInterval`,
/// logging the failure once until the delivery recovers. [wake] cuts any
/// wait short, so a change the server itself wrote leaves as soon as its
/// transaction commits, the wait only bounding the delay of a write made
/// outside the server.
///
/// `Reactions.start` and `Reactions.stop` drive the one loop of the
/// server, which runs [_turn] each time:
///
/// ```dart
/// final loop = _DeliveryLoop(Reactions.deliver)..start();
/// loop.wake(); // a write committed: the next turn starts now
/// await loop.stop(); // the turn in flight finishes first
/// ```
final class _DeliveryLoop {
  /// The loop that runs [_turn], which answers how many changes it claimed.
  _DeliveryLoop(this._turn);

  /// The wait after each failed turn, from `Reactions.interval` up to
  /// `Reactions.maxInterval`.
  static const Backoff _failedTurn = Backoff(
    Reactions.interval,
    max: Reactions.maxInterval,
  );

  /// One turn of the delivery, which answers how many changes it claimed.
  final Future<int> Function() _turn;

  /// Whether the loop runs.
  bool _running = false;

  /// The loop, while it runs.
  Future<void>? _done;

  /// The wait between two turns, which [wake] and [stop] cut short.
  Completer<void>? _pause;

  /// Whether [wake] was called while a turn ran, so that the next one
  /// starts without waiting.
  bool _woken = false;

  /// Starts the loop; does nothing when it runs already.
  void start() {
    if (_running) return;
    _running = true;
    _done = _deliverUntilStopped();
  }

  /// Starts the next turn now, or right after the turn in flight;
  /// does nothing while the loop is stopped.
  ///
  /// Many calls during one turn take one turn more, not one each, so a
  /// burst of writes costs the claims the outbox needs, not a claim per
  /// write.
  void wake() {
    if (!_running) return;
    final pause = _pause;
    if (pause != null && !pause.isCompleted) {
      pause.complete();
      return;
    }
    _woken = true;
  }

  /// Stops the loop, letting the turn in flight finish.
  Future<void> stop() async {
    _running = false;
    final pause = _pause;
    if (pause != null && !pause.isCompleted) pause.complete();
    await _done;
    _done = null;
  }

  /// Runs turns until [stop], waiting between them as the last one says.
  Future<void> _deliverUntilStopped() async {
    var failures = 0;
    while (_running) {
      _woken = false;
      Duration wait;
      try {
        final claimed = await _turn();
        if (failures > 0) {
          _log.info(
            'outbox delivered again',
            fields: {'failed_turns': failures},
          );
          failures = 0;
        }
        wait = claimed < Reactions.batchSize
            ? Reactions.interval
            : Duration.zero;
      } on Object catch (error) {
        failures++;
        if (failures == 1) {
          _log.warning('outbox not delivered', fields: {'reason': '$error'});
        }
        wait = _failedTurn.after(failures);
      }
      if (wait > Duration.zero && _running && !_woken) await _sleep(wait);
    }
  }

  /// Waits [wait], or less when [stop] is called.
  Future<void> _sleep(Duration wait) {
    final pause = _pause = Completer<void>();
    final timer = Timer(wait, () {
      if (!pause.isCompleted) pause.complete();
    });
    return pause.future.whenComplete(timer.cancel);
  }
}
