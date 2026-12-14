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

import '../errors/service_setup_error.dart';
import 'lifecycle_callbacks.dart';
import 'release_all.dart';
import 'service_slot.dart';

/// The services of a project, one [ServiceSlot] each, for the code
/// `scribe generate` writes.
///
/// The generated `Services` holds one scope and takes a slot from it for
/// each service. The scope releases the services in the reverse order of
/// their creation.
final class ServiceScope {
  /// Every slot taken from this scope.
  final List<ServiceSlot<Object>> _slots = [];

  /// The slots whose service was created, the first created first.
  final List<ServiceSlot<Object>> _created = [];

  /// The [initialize] still running, `null` when none is.
  Future<void>? _initializing;

  /// What [isInitialized] shows.
  final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether [initialize] completed and [dispose] was not called since, now
  /// and as it changes; a failed [initialize] and the services put by hand
  /// in their slots leave it `false`.
  late final Observable<bool> isInitialized = _isInitialized.toObservable();

  /// A new, empty slot for a [T].
  ServiceSlot<T> slot<T extends Object>() {
    final slot = ServiceSlot<T>(_didCreate);
    _slots.add(slot);
    return slot;
  }

  /// Runs [create], which fills the slots, once at a time.
  ///
  /// Calling it again while it runs completes with the first call. When
  /// [create] throws, the services it created are released, the last created
  /// first, every slot is emptied, and the error is thrown, so that a later
  /// call starts again from empty slots.
  ///
  /// Throws a [ServiceAlreadyRegisteredError], before [create] runs, when a
  /// slot is already filled.
  Future<void> initialize(CreateServices create) async {
    if (_initializing case final running?) return running;
    for (final slot in _slots) {
      slot.checkEmpty();
    }
    return _initializing = _initialize(create);
  }

  /// Empties every slot, then releases the services that were created, the
  /// last created first, so that a service is still there while the ones
  /// that need it release.
  ///
  /// It waits for an [initialize] still running first. Every slot reads
  /// empty once it returns, until it is filled again. When a service throws
  /// while it releases, the others are still released, and the first error
  /// is thrown once they all are.
  Future<void> dispose() async {
    if (_initializing case final running?) {
      await running.then<void>((_) {}, onError: (Object _) {});
    }
    await _release();
  }

  /// Records that [slot] now holds its service, so that [dispose] releases it
  /// before the services created earlier.
  void _didCreate(ServiceSlot<Object> slot) => _created.add(slot);

  /// Runs [create], and releases what it created when it throws.
  Future<void> _initialize(CreateServices create) async {
    try {
      await create();
      _isInitialized.setTrue();
    } on Object {
      try {
        await _release();
      } on Object {
        // The error of the start explains more than one of the release.
      }
      rethrow;
    } finally {
      _initializing = null;
    }
  }

  /// Empties every slot, then releases the services that were created, the
  /// last created first.
  Future<void> _release() {
    _isInitialized.setFalse();
    final disposes = [for (final slot in _created.reversed) ?slot.disposer];
    _created.clear();
    for (final slot in _slots) {
      slot.empty();
    }
    return releaseAll(disposes);
  }
}
