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

import 'package:scribe/src/process/logging/logger.dart';

/// The line written for a call that threw at a place where the work must go
/// on: a lock, a state, a renewal, an observer, an action on a message, a
/// turn of a polling loop.
///
/// The queues and the crons keep running whatever Valkey, a broker or an
/// observer throws, and each such place has to tell two failures apart in
/// the log. An [Exception] is what a service that does not answer throws, a
/// failure of the moment, and its message is enough. Anything else, such as
/// the `StateError` of a closed client or a bug, is a fault, and only its
/// trace locates it.
///
/// A place that must go on catches everything and hands it to [failure].
///
/// ```dart
/// try {
///   await broker.acknowledge(queue, message);
/// } on Object catch (error, stackTrace) {
///   _log.failure('job not acknowledged', {'queue': queue}, error, stackTrace);
/// }
/// ```
extension FailureLog on Logger {
  /// Logs [message] with [fields] for a call that threw [error].
  ///
  /// An [Exception] is logged as a warning naming it in `reason`; anything
  /// else as an error with [error] and the [stackTrace] that locates it.
  /// Both lines carry the same [message], so one search finds the failure
  /// whatever its kind.
  void failure(
    String message,
    Map<String, Object?> fields,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error is Exception) {
      warning(message, fields: {...fields, 'reason': '$error'});
    } else {
      this.error(message, fields: fields, error: error, stackTrace: stackTrace);
    }
  }
}
