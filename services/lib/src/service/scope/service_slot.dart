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

import '../errors/service_setup_error.dart';
import 'created_service.dart';
import 'lifecycle_callbacks.dart';

/// What a [ServiceSlot] calls once its service was created, so that its
/// scope releases it before the services created earlier.
typedef ServiceCreated = void Function(ServiceSlot<Object> slot);

/// The place of one service in a `ServiceScope`: empty, holding what creates
/// it on its first read, or holding it.
final class ServiceSlot<T extends Object> {
  /// An empty slot, which tells [onCreated] once its service was created.
  ///
  /// Only `ServiceScope.slot` creates one.
  ServiceSlot(ServiceCreated onCreated) : _onCreated = onCreated;

  /// Tells the scope that releases this service that it was created.
  final ServiceCreated _onCreated;

  /// The service, `null` until it is set or created.
  T? _service;

  /// What releases [_service], `null` when it holds nothing.
  ServiceDispose? _dispose;

  /// What creates the service on its first read, `null` once it is created
  /// or when the service is not lazy.
  ServiceCreate<T>? _create;

  /// Whether [_create] is running, so that a read during it is a cycle.
  bool _isCreating = false;

  /// The service, created now when it is lazy and never read.
  ///
  /// Throws a [ServicesNotInitializedError] when the slot is empty, which
  /// means `Services.initialize()` has not run, and a [ServiceCycleError]
  /// when creating a lazy service reads it again through the services it
  /// needs.
  @pragma('vm:prefer-inline')
  T get service => _service ?? _createService();

  /// Whether the slot holds a service, or what creates it.
  bool get isFilled => _service != null || _create != null;

  /// What releases the service, `null` when it holds nothing or was not
  /// created, read by `ServiceScope.dispose`.
  ServiceDispose? get disposer => _dispose;

  /// Fills the slot with [service], released by [dispose].
  ///
  /// Throws a [ServiceAlreadyRegisteredError] when the slot is already
  /// filled.
  void set({required T service, ServiceDispose? dispose}) {
    checkEmpty();
    _hold(service: service, dispose: dispose);
  }

  /// Awaits [init], then fills the slot with [service], released by
  /// [dispose], so that the slot is only read once the service is ready.
  ///
  /// When [init] throws, the slot stays empty and [service] is not released.
  /// Throws a [ServiceAlreadyRegisteredError] when the slot was filled
  /// meanwhile.
  Future<void> start({required T service, required ServiceInit init, ServiceDispose? dispose}) async {
    await init();
    set(service: service, dispose: dispose);
  }

  /// Fills the slot with [create], which builds the service the first time
  /// it is read.
  ///
  /// Throws a [ServiceAlreadyRegisteredError] when the slot is already
  /// filled.
  void setLazy(ServiceCreate<T> create) {
    checkEmpty();
    _create = create;
  }

  /// Forgets the service, what releases it and what creates it, without
  /// releasing it: `ServiceScope.dispose` does that.
  void empty() {
    _service = null;
    _dispose = null;
    _create = null;
  }

  /// Throws a [ServiceAlreadyRegisteredError] when the slot is already
  /// filled: a second service would hide the first, which nobody would
  /// release.
  void checkEmpty() {
    if (isFilled) {
      throw ServiceAlreadyRegisteredError(T);
    }
  }

  /// Creates the lazy service, or throws when there is nothing to create.
  T _createService() {
    final create = _create;
    if (create == null) {
      throw ServicesNotInitializedError(T);
    }
    if (_isCreating) {
      throw ServiceCycleError(T);
    }
    _isCreating = true;
    try {
      final created = create();
      _create = null;
      _hold(service: created.service, dispose: created.dispose);
      return created.service;
    } finally {
      _isCreating = false;
    }
  }

  /// Keeps [service] and [dispose], and tells the scope it was created.
  void _hold({required T service, required ServiceDispose? dispose}) {
    _service = service;
    _dispose = dispose;
    _onCreated(this);
  }
}
