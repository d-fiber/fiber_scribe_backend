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

/// The services of a scribe project, in one import.
///
/// A service is an interface the routes read and a class marked
/// `@Service()` that extends `ServiceImpl`. `scribe generate` reads those
/// classes and writes `lib/gen/services.dart`, with `Services`, one typed
/// getter per service, and `ScribeServices`, which starts and stops them.
///
/// ```dart
/// // lib/src/billing/invoice_service.dart
/// import 'package:fiber_scribe_services/fiber_scribe_services.dart';
///
/// abstract interface class InvoiceService {
///   Future<Invoice> issue(Order order);
/// }
///
/// @Service()
/// final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
///   @override
///   Future<Invoice> issue(Order order) async => ...;
/// }
///
/// // main.dart
/// await ScribeServices.initialize();
/// Services.billing.invoice.issue(order);
/// ```
///
/// The observables (`Observable`, `ObservableBoolean`...) come with it, for
/// the state a service shares, such as `ScribeServices.isInitialized`.
library;

export 'package:fiber_observable/fiber_observable.dart';

export 'src/service/errors/service_setup_error.dart';
export 'src/service/service.dart';
export 'src/service/service_impl.dart';
