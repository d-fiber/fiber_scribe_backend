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

import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The functions a project gives a capability to hear one kind of news, such
/// as a cron that failed or an email the service took, run in the process
/// that made the news.
///
/// A project wants an alert when a cron fails or a count of the emails sent,
/// and that belongs to the project, not to the cron or to the mail. A
/// callback carries it out of the capability without a queue: it runs right
/// away, on the instance that ran the cron or delivered the email, so a
/// reaction that must survive a restart or be retried pushes a job of its
/// own from the callback.
///
/// The callbacks run one after the other, in the order [add] received them,
/// each awaited before the next. One that throws is logged as `callback
/// failed`, with the name of these callbacks and the fields of the news, and
/// the next one runs all the same: a callback reports on the work, and never
/// stops it. With no callback, [tell] returns before anything is built.
///
/// ```dart
/// final failed = Callbacks<CronEvent>('failed', const Logger('cron'));
/// failed.add((event) async => alerts.send(event.cron));
/// await failed.tell(() => event, {'cron': event.cron});
/// ```
final class Callbacks<T> {
  /// No callback yet, named [name] in the lines the logger of the
  /// capability writes for one that throws.
  Callbacks(this.name, this._log);

  /// The name of the news these callbacks hear, such as `failed`, written in
  /// the field `callback` of a failure line.
  final String name;

  /// The logger of the capability that owns these callbacks.
  final Logger _log;

  /// The callbacks, in the order [add] received them.
  final List<Future<void> Function(T event)> _callbacks = [];

  /// Runs [callback] after those added before it, each time [tell] is called.
  void add(Future<void> Function(T event) callback) => _callbacks.add(callback);

  /// Runs each callback, in order, on the event [build] makes, built once and
  /// only when there is a callback; one that throws is logged with [fields]
  /// and the next one runs.
  Future<void> tell(T Function() build, Map<String, Object?> fields) async {
    if (_callbacks.isEmpty) return;
    final event = build();
    for (final callback in List.of(_callbacks)) {
      try {
        await callback(event);
      } on Object catch (error, stackTrace) {
        _log.failure(
          'callback failed',
          {'callback': name, ...fields},
          error,
          stackTrace,
        );
      }
    }
  }

  /// Forgets every callback, which the `reset` of a capability calls between
  /// two tests.
  void clear() => _callbacks.clear();
}
