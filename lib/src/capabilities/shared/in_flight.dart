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

/// The work started on this instance and not yet ended, kept so that it can
/// be counted and waited for.
///
/// A consumer of a queue and the scheduler of the crons start work they do
/// not await, a group of jobs or a try, since the loop must go on, and yet
/// they must know how much runs to fill their slots, and wait for it when
/// the server stops or a test checks what the work did. Each future is
/// forgotten the moment it completes, so the set never grows with work
/// already done.
///
/// [add] keeps a future until it completes, then calls the `onDone` given
/// to the constructor, [length] counts what runs, and [settled] waits for
/// it. The futures it holds are expected not to fail: one that does fails
/// [settled] too, so a caller whose work may throw catches and logs first.
///
/// ```dart
/// final running = InFlight(onDone: wakeTheLoop);
/// running.add(handle(messages));
/// await running.settled();
/// ```
final class InFlight {
  /// An empty set of work, calling [onDone] each time a future completes.
  InFlight({void Function()? onDone}) : _onDone = onDone;

  /// What runs when a future completes, such as waking a loop that waits
  /// for a free slot.
  final void Function()? _onDone;

  /// The futures added and not yet completed.
  final Set<Future<void>> _futures = {};

  /// How many futures added have not completed.
  int get length => _futures.length;

  /// The futures added and not yet completed, as they are now.
  List<Future<void>> get futures => _futures.toList();

  /// Keeps [work] until it completes, then forgets it and calls `onDone`.
  void add(Future<void> work) {
    _futures.add(work);
    work.whenComplete(() {
      _futures.remove(work);
      _onDone?.call();
    });
  }

  /// Waits for every future added so far, and not for those added while it
  /// waits.
  Future<void> settled() => Future.wait(_futures.toList());
}
