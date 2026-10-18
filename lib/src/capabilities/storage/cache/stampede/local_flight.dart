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

import 'package:scribe/src/types/values/clock.dart';

/// The computations of this process that callers asking for the same key at
/// once share.
///
/// When a page asks for one key three times while the first answer is in
/// flight, one computation runs and the three get its result. A computation
/// is joined only if it started recently: a caller arriving later is a
/// caller of its own, so that one computation that never answers cannot keep
/// a key out of service long after its source came back.
///
/// The cache runs every computation of `CacheClient.upsert` through one.
///
/// ```dart
/// final flight = LocalFlight();
/// final [a, b] = await Future.wait([
///   flight.run('order/7', () => loadOrder('7')),
///   flight.run('order/7', () => loadOrder('7')),
/// ]); // one call of loadOrder, and both get its result
/// ```
final class LocalFlight {
  /// A flight whose computations are joined for [window] after they start.
  LocalFlight({this.window = const Duration(milliseconds: 50)});

  /// How long after it starts a computation is joined.
  final Duration window;

  /// The computations still running, by key, with the instant each started.
  final Map<String, (DateTime, Future<Object?>)> _inFlight = {};

  /// The result of [compute] for [key], shared with a recent caller of the
  /// same key.
  Future<T> run<T>(String key, Future<T> Function() compute) {
    final now = Clock.now();
    final current = _inFlight[key];
    if (current != null && now.difference(current.$1) < window) {
      return current.$2.then((value) => value as T);
    }
    final future = compute();
    _inFlight[key] = (now, future);
    void forget() {
      if (identical(_inFlight[key]?.$2, future)) _inFlight.remove(key);
    }

    return future.whenComplete(forget);
  }
}
