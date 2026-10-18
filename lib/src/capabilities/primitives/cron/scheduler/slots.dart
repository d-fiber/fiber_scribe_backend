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
import 'dart:collection';

/// The places for work on one instance: at most [size] tries run at once, and
/// the others wait, first come first served.
///
/// A project with forty crons on `Schedule.hourly()` would start forty tries in
/// the same second, each holding connections to the database; the slots cap
/// how many run together on one instance.
///
/// A try takes a place before its work starts, and gives it back once the work
/// has really ended, even past its timeout.
///
/// ```dart
/// final slots = Slots(20);
/// await slots.take();
/// try {
///   await work();
/// } finally {
///   slots.give();
/// }
/// ```
final class Slots {
  /// [size] places, at least one.
  ///
  /// Throws an [ArgumentError] for fewer than one: no try would ever get a
  /// place, and each would wait for ever.
  Slots(this.size) {
    if (size < 1) {
      throw ArgumentError.value(size, 'size', 'must be 1 or more');
    }
  }

  /// How many tries run at once.
  final int size;

  /// The tries waiting for a place, in the order they asked.
  final Queue<Completer<void>> _waiting = Queue();

  /// How many places are taken.
  int _busy = 0;

  /// Takes a place, waiting for one to be given back when none is free.
  Future<void> take() async {
    if (_busy < size) {
      _busy++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  /// Gives a place back, to the first try waiting for one, or to the free
  /// places.
  void give() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _busy--;
    }
  }
}
