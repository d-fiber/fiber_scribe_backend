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

import 'package:fiber_observable/fiber_observable.dart';

import '../scope/lifecycle_callbacks.dart';

/// What the generated `Services.initialize()` and `Services.close()` run:
/// the start of the services and their release.
///
/// The start is one place so that what a project needs before its first
/// service, and releases after its last one, starts here, around the
/// services, without a change to the code `scribe generate` writes.
abstract final class ServicesStartup {
  /// The [initialize] running or completed, `null` before it and once
  /// [close] started.
  static Future<void>? _initializing;

  /// The [close] running, `null` when none is.
  static Future<void>? _closing;

  /// What [isInitialized] shows.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether [initialize] completed and [close] was not called since, now and
  /// as it changes; a failed [initialize] leaves it `false`.
  static final Observable<bool> isInitialized = _isInitialized.toObservable();

  /// Runs [createServices], which creates the services of the generated
  /// `Services`.
  ///
  /// Calling it again while it runs or once it ran gives the future of the
  /// first call. Called while a [close] runs, it starts once that [close]
  /// completed. When it throws, what it started is released with
  /// [disposeServices], and a later call tries again.
  static Future<void> initialize({
    required CreateServices createServices,
    required DisposeServices disposeServices,
  }) {
    if (_initializing case final running?) return running;
    late final Future<void> started;
    started = _startAfterClose(createServices).catchError((Object error, StackTrace stackTrace) async {
      if (identical(_initializing, started)) {
        _initializing = null;
      }
      try {
        await disposeServices();
      } on Object {
        // The error of the start explains more than one of the release.
      }
      Error.throwWithStackTrace(error, stackTrace);
    });
    return _initializing = started;
  }

  /// Releases the services with [disposeServices], which also releases the
  /// fakes a test registered.
  ///
  /// Before [initialize], it releases only those fakes. Calling it again
  /// while it runs gives the future of the first call. It waits for an
  /// [initialize] still running, and does nothing more when that one failed,
  /// since it released what it started itself.
  static Future<void> close(DisposeServices disposeServices) {
    final initializing = _initializing;
    if (initializing == null) return _closing ?? disposeServices();
    _initializing = null;
    late final Future<void> closing;
    closing = _closeAfter(initializing: initializing, disposeServices: disposeServices).whenComplete(() {
      if (identical(_closing, closing)) {
        _closing = null;
      }
    });
    return _closing = closing;
  }

  /// Waits for a [close] still running, then runs [createServices].
  static Future<void> _startAfterClose(CreateServices createServices) async {
    if (_closing case final closing?) {
      await closing.then<void>((_) {}, onError: (Object _) {});
    }
    await createServices();
    _isInitialized.setTrue();
  }

  /// Waits for [initializing] when it has not completed, then releases the
  /// services with [disposeServices]; does nothing when it failed.
  static Future<void> _closeAfter({
    required Future<void> initializing,
    required DisposeServices disposeServices,
  }) async {
    if (!_isInitialized.value) {
      try {
        await initializing;
      } on Object {
        return;
      }
    }
    _isInitialized.setFalse();
    await disposeServices();
  }
}
