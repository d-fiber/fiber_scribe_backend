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

/// The base of every class marked `@Service()`.
///
/// It gives a service two moments to override: [init], to get ready before
/// anything reads it, and [dispose], to release what it holds when the
/// server stops.
///
/// Each service exists once, and is read through the type it implements,
/// never as a `ServiceImpl`: the class below is read as a `RateService`.
///
/// ```dart
/// @Service()
/// final class RateServiceImpl extends ServiceImpl implements RateService {
///   Timer? _refresh;
///
///   @override
///   Future<void> init() async {
///     await _load();
///     _refresh = Timer.periodic(const Duration(hours: 1), (_) => _load());
///   }
///
///   @override
///   void dispose() => _refresh?.cancel();
/// }
/// ```
///
/// A value that has to be awaited, such as a key read from a vault, is read
/// in [init] into a `late final` field. Nothing reads the service before its
/// [init] completes, so the routes read that value without `await`.
abstract class ServiceImpl {
  /// A service with nothing to prepare nor to release, until a subclass
  /// overrides [init] or [dispose].
  const ServiceImpl();

  /// Prepares this service, once, before anything reads it: loads its data,
  /// opens its connections, starts its timers.
  ///
  /// The services that need this one are created only once it completes.
  /// Services that do not need one another run their [init] at the same
  /// time, so one must not count on another having run; `@Service(order:)`
  /// sets that order when it matters. A lazy service cannot override it.
  Future<void> init() async {}

  /// Releases what this service holds, once, when the server or the test
  /// stops the services.
  ///
  /// The services this one needs are released after it, so it can still use
  /// them here. A lazy service that was never read is never released.
  FutureOr<void> dispose() {}
}
