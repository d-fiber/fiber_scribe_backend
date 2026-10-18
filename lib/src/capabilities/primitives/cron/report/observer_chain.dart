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

import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// Observers told one after the other, in their order, as one observer.
///
/// The runner and the loop talk to a single [CronObserver]; the chain lets
/// them reach several without knowing how many there are.
///
/// Each news goes to each observer in turn, and the next waits for the
/// previous. The order is the contract: `Scheduler` puts the log first, then
/// the state, then the events, so that a subscriber who reads the state finds
/// the try it hears about. The chain never throws: an observer that throws
/// anyway is logged as `observer failed`, an error with its trace and the type
/// of the observer, and the next observer is told all the same, so a fault in
/// one reader never stops a cron nor leaves its lease and its slot taken.
///
/// ```dart
/// const observer = ObserverChain([LogObserver(), StateObserver(), CallbackObserver()]);
/// await observer.hear(TryEnded(attempt, outcome));
/// ```
final class ObserverChain implements CronObserver {
  /// The chain of [observers], told in their order.
  const ObserverChain(List<CronObserver> observers) : _observers = observers;

  /// The observers, in the order they are told.
  final List<CronObserver> _observers;

  /// Gives each observer in turn [news], logging what one throws rather than
  /// letting it stop the others.
  @override
  Future<void> hear(CronNews news) async {
    for (final observer in _observers) {
      try {
        await observer.hear(news);
      } on Object catch (error, stackTrace) {
        _log.error(
          'observer failed',
          fields: {
            ...news.attempt.fields,
            'observer': '${observer.runtimeType}',
          },
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }
}
