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

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:fiber_scribe_services/fiber_scribe_services.dart' show Observable, ServiceNotRegistrableError;
import 'package:fiber_scribe_services/registry.dart'
    show CreatedService, ServiceDispose, ServiceScope, ServiceSlot, ServicesStartup;
import '../src/billing/invoice_service.dart';
import '../src/billing/payment_service.dart';
import '../src/billing/tax/tax_service.dart';
import '../src/clock/clock_service.dart';
import '../src/greeting_service.dart';
import '../src/http/http_client.dart';
import '../src/report/report_service.dart';

/// Every service of this package, read through one getter each.
///
/// A service is reached by the folder of its file: a service of `lib/src/billing/invoice_service.dart`
/// is read with `Services.billing.invoice`. The getters are ready once `ScribeServices.initialize()`
/// completed. `scribe generate` writes this class from the classes marked `@Service()`.
abstract final class Services {
  static final ServiceScope _scope = ServiceScope();

  static final ServiceSlot<InvoiceService> _billingInvoices = _scope.slot();
  static final ServiceSlot<PaymentService> _billingPayment = _scope.slot();
  static final ServiceSlot<TaxService> _billingTaxTax = _scope.slot();
  static final ServiceSlot<ClockService> _clockClock = _scope.slot();
  static final ServiceSlot<GreetingService> _greeting = _scope.slot();
  static final ServiceSlot<HttpClient> _httpHttpClient = _scope.slot();
  static final ServiceSlot<ReportService> _reportReport = _scope.slot();

  /// Creates every service, so that each getter is ready to read.
  ///
  /// `ScribeServices.initialize()` calls it. A test that only needs the services calls it alone, and
  /// [Services.dispose] once it ends:
  ///
  /// ```dart
  /// await Services.initialize();
  /// addTearDown(Services.dispose);
  /// ```
  ///
  /// A service is created after the services it needs, and its `init()` completes before anything reads it; the
  /// services that do not need one another start together. A lazy service is created the first time its getter is
  /// read.
  ///
  /// When a service throws, from its constructor or its `init()`, the services already started are released and the
  /// error is thrown, so that a later call starts again. Calling it again while it runs completes with the first
  /// call. Throws a `ServiceAlreadyRegisteredError` when a service is already there, created by an earlier call or
  /// put by [register].
  static Future<void> initialize() => _scope.initialize(_create);

  static Future<void> _create() async {
    _greeting.setLazy(() {
      final service = GreetingServiceImpl(_clockClock.service);
      return CreatedService(service: service, dispose: service.dispose);
    });
    _reportReport.setLazy(() {
      final service = ReportServiceImpl();
      return CreatedService(service: service, dispose: service.dispose);
    });
    final $clockClock = ClockServiceImpl();
    await _clockClock.start(service: $clockClock, init: $clockClock.init, dispose: $clockClock.dispose);
    final $httpHttpClient = HttpClientImpl();
    final $billingTaxTax = TaxServiceImpl();
    _billingTaxTax.set(service: $billingTaxTax);
    await _httpHttpClient.start(service: $httpHttpClient, init: $httpHttpClient.init, dispose: $httpHttpClient.dispose);
    final $billingPayment = PaymentServiceImpl(_httpHttpClient.service, _clockClock.service);
    await _billingPayment.start(service: $billingPayment, init: $billingPayment.init, dispose: $billingPayment.dispose);
    final $billingInvoices = InvoiceServiceImpl(payments: _billingPayment.service, greeting: _greeting.service);
    await _billingInvoices.start(service: $billingInvoices, init: $billingInvoices.init);
  }

  /// Releases every service, the last created first, so that a service can still use the services it needs in its
  /// `dispose()`. The fakes of [register] are released too, and the getters throw until [initialize] runs again.
  ///
  /// When a service throws while it releases, the others are still released and the first error is thrown at the
  /// end.
  static Future<void> dispose() => _scope.dispose();

  /// Whether the services are created and ready to read, now and as it changes: `false` before [initialize]
  /// completes, after a failed one, after [dispose], and when only fakes of [register] are there.
  static Observable<bool> get isInitialized => _scope.isInitialized;

  /// Puts [service] in place of the service read as [T], so that a test reads a fake through the same
  /// getter as the server; [dispose], when given, runs on [Services.dispose].
  ///
  /// ```dart
  /// Services.register<InvoiceService>(service: FakeInvoiceService());
  /// addTearDown(Services.dispose);
  /// ```
  ///
  /// Throws a [ServiceNotRegistrableError] when no service is read as [T], and a
  /// `ServiceAlreadyRegisteredError` when the service read as [T] is already there.
  static void register<T extends Object>({required T service, ServiceDispose? dispose}) {
    if (T == InvoiceService) {
      _billingInvoices.set(service: service as InvoiceService, dispose: dispose);
      return;
    }
    if (T == PaymentService) {
      _billingPayment.set(service: service as PaymentService, dispose: dispose);
      return;
    }
    if (T == TaxService) {
      _billingTaxTax.set(service: service as TaxService, dispose: dispose);
      return;
    }
    if (T == ClockService) {
      _clockClock.set(service: service as ClockService, dispose: dispose);
      return;
    }
    if (T == GreetingService) {
      _greeting.set(service: service as GreetingService, dispose: dispose);
      return;
    }
    if (T == HttpClient) {
      _httpHttpClient.set(service: service as HttpClient, dispose: dispose);
      return;
    }
    if (T == ReportService) {
      _reportReport.set(service: service as ReportService, dispose: dispose);
      return;
    }
    throw ServiceNotRegistrableError(T);
  }

  /// The services in the folder `billing`.
  static const BillingServices billing = BillingServices._();

  /// The services in the folder `clock`.
  static const ClockServices clock = ClockServices._();

  /// The services in the folder `report`.
  static const ReportServices report = ReportServices._();

  /// The [GreetingService] of this package, an instance of [GreetingServiceImpl] created on its first read.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  static GreetingService get greeting => _greeting.service;
}

/// The services in the folder `billing`.
final class BillingServices {
  const BillingServices._();

  /// The services in the folder `billing/tax`.
  BillingTaxServices get tax => const BillingTaxServices._();

  /// The [PaymentService] of this package, an instance of [PaymentServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  PaymentService get payment => Services._billingPayment.service;

  /// The [InvoiceService] of this package, an instance of [InvoiceServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  InvoiceService get invoices => Services._billingInvoices.service;
}

/// The services in the folder `billing/tax`.
final class BillingTaxServices {
  const BillingTaxServices._();

  /// The [TaxService] of this package, an instance of [TaxServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  TaxService get tax => Services._billingTaxTax.service;
}

/// The services in the folder `clock`.
final class ClockServices {
  const ClockServices._();

  /// The [ClockService] of this package, an instance of [ClockServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  ClockService get clock => Services._clockClock.service;
}

/// The services in the folder `report`.
final class ReportServices {
  const ReportServices._();

  /// The [ReportService] of this package, an instance of [ReportServiceImpl] created on its first read.
  ///
  /// Throws a `ServicesNotInitializedError` when read before `Services.initialize()`.
  ReportService get report => Services._reportReport.service;
}

/// Starts and stops the services of this package, around the server that reads them.
///
/// The server awaits [initialize] before it serves, and [close] once it stopped serving:
///
/// ```dart
/// await ScribeServices.initialize();
/// // serve
/// await ScribeServices.close();
/// ```
abstract final class ScribeServices {
  /// Creates every service, each after the services it needs, and completes once each `init()` completed.
  ///
  /// Calling it again gives the future of the first call. When it throws, what it started is released and a later
  /// call tries again.
  static Future<void> initialize() =>
      ServicesStartup.initialize(createServices: Services.initialize, disposeServices: Services.dispose);

  /// Whether the services are started, now and as it changes: `false` before [initialize] completes, after a failed
  /// one and after [close].
  static Observable<bool> get isInitialized => ServicesStartup.isInitialized;

  /// Releases every service [initialize] created, the last created first. Does nothing before [initialize].
  static Future<void> close() => ServicesStartup.close(Services.dispose);
}
