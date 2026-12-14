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

/// A mistake in the setup or the use of the services, which the project has
/// to fix: each message says what to write.
///
/// A test matches the exact class:
///
/// ```dart
/// expect(() => Services.billing.invoice, throwsA(isA<ServicesNotInitializedError>()));
/// ```
sealed class ServiceSetupError extends StateError {
  /// The error named [name] about the service read as [type], which
  /// explains itself with `message`.
  ServiceSetupError({required this.name, required this.type, required String message}) : super(message);

  /// The name of the error, as its class is named.
  final String name;

  /// The type the service is read as.
  final Type type;

  @override
  String toString() => '$name: $message';
}

/// A service was read before `ScribeServices.initialize()` created it, or
/// after `ScribeServices.close()` released it.
final class ServicesNotInitializedError extends ServiceSetupError {
  /// The error of the service read as [type] while it is not there.
  ServicesNotInitializedError(Type type)
    : super(
        name: 'ServicesNotInitializedError',
        type: type,
        message:
            'No $type yet: await ScribeServices.initialize() before the server '
            'starts, or Services.initialize() in a test, before reading a service.',
      );
}

/// A lazy service read itself while it was being created, through one of
/// the services it needs.
final class ServiceCycleError extends ServiceSetupError {
  /// The error of the lazy service read as [type] that needs itself.
  ServiceCycleError(Type type)
    : super(
        name: 'ServiceCycleError',
        type: type,
        message: '$type needs itself to be created: one of the services it needs reads it.',
      );
}

/// A service was set, created or registered where one is already there,
/// which would hide the first one, never released.
final class ServiceAlreadyRegisteredError extends ServiceSetupError {
  /// The error of a second service read as [type].
  ServiceAlreadyRegisteredError(Type type)
    : super(
        name: 'ServiceAlreadyRegisteredError',
        type: type,
        message: 'A $type is already there: call Services.dispose() before setting another one.',
      );
}

/// `Services.register<T>()` was called with a type no service is read as,
/// such as the class of a service rather than its interface.
final class ServiceNotRegistrableError extends ServiceSetupError {
  /// The error of `Services.register()` called with [type].
  ServiceNotRegistrableError(Type type)
    : super(
        name: 'ServiceNotRegistrableError',
        type: type,
        message:
            'No service is read as $type: name the type its getter returns, as in '
            'Services.register<InvoiceService>(service: fake).',
      );
}
