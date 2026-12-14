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

import 'package:meta/meta_meta.dart';

import 'service_impl.dart';

/// Marks a class as a service of the project, created by
/// `ScribeServices.initialize()` and read through a getter of the generated
/// `Services`.
///
/// Use it on every class that holds state or work several routes share: a
/// repository, a client of another API, a cache. Without it, each service is
/// created by hand before the server starts, in an order to fix again each
/// time a constructor changes. With it, `scribe generate` reads the
/// constructors, creates the services in the right order and writes their
/// getters.
///
/// ```dart
/// // lib/src/billing/invoice_service.dart
/// abstract interface class InvoiceService {
///   Future<Invoice> issue(Order order);
/// }
///
/// @Service()
/// final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
///   final PaymentService _payments;
///
///   InvoiceServiceImpl(this._payments);
///
///   @override
///   Future<Invoice> issue(Order order) async => ...;
/// }
///
/// Services.billing.invoice; // an InvoiceService
/// ```
///
/// The class extends [ServiceImpl]. From it, `scribe generate` takes:
///
/// - its public unnamed constructor, whose parameters typed as another
///   service receive that service. A required parameter of any other type
///   is refused; an optional one keeps its default value;
/// - the type it is read as: its abstract superclass, else its only
///   interface, else the class itself;
/// - its getter: that type without its `Service` suffix, in the group of the
///   folder of its file, a first `src` folder skipped.
@Target({TargetKind.classType})
final class Service {
  /// Marks a service, created when the server starts unless [isLazy] is
  /// `true`, and read through a getter of `Services` unless [isInternal] is
  /// `true`.
  const Service({this.name, this.isLazy = false, this.order, this.isInternal = false});

  /// The name of the getter of the service, in place of the one taken from
  /// its type.
  ///
  /// `@Service(name: 'mailer')` on a `TransactionalMailService` gives
  /// `Services.mail.mailer` rather than `Services.mail.transactionalMail`.
  /// It is a lowerCamelCase name, or `scribe generate` refuses it.
  final String? name;

  /// Whether the service is created the first time its getter is read,
  /// rather than when the server starts.
  ///
  /// Use it for a service only a few routes use: the start of the server
  /// then does not wait for it, and a process that never serves those
  /// routes never creates it. A getter cannot wait, so a lazy service
  /// cannot override [ServiceImpl.init]: `scribe generate` refuses it.
  final bool isLazy;

  /// When the service starts, among the services that do not need one
  /// another: `0` when `null`, the smaller first.
  ///
  /// A service always starts after the services its constructor takes, and
  /// the others start together. Use [order] for a need no constructor shows,
  /// such as a service that reports the errors of the others and has to be
  /// ready first:
  ///
  /// ```dart
  /// @Service(order: -1)
  /// final class ErrorReportServiceImpl extends ServiceImpl implements ErrorReportService {}
  /// ```
  ///
  /// `scribe generate` refuses a service with a smaller order than a
  /// service it needs, and a lazy service with an order.
  final int? order;

  /// Whether the service is only given to the services that need it,
  /// without a getter in `Services`.
  ///
  /// Use it for a service that exists to be passed to other services, such
  /// as the HTTP client of the clients of other APIs: the routes cannot
  /// reach it. A test still replaces it with `Services.register()`.
  ///
  /// `scribe generate` refuses an internal service with a [name], since it
  /// has no getter, and a lazy one no service needs, since nothing would
  /// ever create it.
  final bool isInternal;
}
