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

import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/testing.dart';

import 'project/gen/services.dart';
import 'project/src/billing/invoice_service.dart';
import 'project/src/billing/payment_service.dart';
import 'project/src/clock/clock_service.dart';
import 'project/src/http/http_client.dart';
import 'project/src/journal/journal.dart';

/// A payment that reaches no other API.
final class _FakePayment implements PaymentService {
  @override
  String pay(int cents) => 'fake-$cents';
}

void main() {
  setUp(Journal.reset);
  tearDown(Services.close);

  group('Services.initialize', () {
    test('starts the services once however many times it is called', () async {
      final first = Services.initialize();
      final second = Services.initialize();

      await first;

      expect(identical(first, second), isTrue);
      expect(Journal.entries.where((entry) => entry.endsWith('.init')), hasLength(4));
    });

    test('starts the clock first by its order, then each service after the services it needs', () async {
      await Services.initialize();

      expect(Journal.entries, ['clock.init', 'http.init', 'payment.init', 'greeting.create', 'invoice.init']);
      expect(Services.isInitialized.value, isTrue);
    });

    test('gives each service the services its constructor takes', () async {
      await Services.initialize();

      final invoice = Services.billing.invoices.issue(1200);

      expect(invoice, 'Hello client, 2026. scribe-1200-2026');
      expect(Services.billing.tax.tax.of(1000), 200);
    });

    test('creates a lazy service no service needs on its first read only, once', () async {
      await Services.initialize();
      final before = [...Journal.entries];

      final first = Services.report.report;
      final second = Services.report.report;

      expect(before, isNot(contains('report.create')));
      expect(Journal.entries.where((entry) => entry == 'report.create'), hasLength(1));
      expect(identical(first, second), isTrue);
    });

    test('releases what started and rethrows when an init() throws, and starts again afterwards', () async {
      Journal.failing = 'payment';

      final start = Services.initialize();

      await expectLater(start, throwsA(isA<StateError>()));
      expect(Journal.entries, ['clock.init', 'http.init', 'payment.init', 'http.dispose', 'clock.dispose']);
      expect(Services.isInitialized.value, isFalse);
      expect(() => Services.clock.clock, throwsA(isA<ServicesNotInitializedError>()));
      Journal.reset();
      await Services.initialize();
      expect(Services.isInitialized.value, isTrue);
    });
  });

  group('Services.close', () {
    test('releases the services the last created first, a lazy one never read left out', () async {
      await Services.initialize();
      Journal.entries.clear();

      await Services.close();

      expect(Journal.entries, ['greeting.dispose', 'payment.dispose', 'http.dispose', 'clock.dispose']);
      expect(Services.isInitialized.value, isFalse);
    });

    test('leaves every getter throwing until the next start', () async {
      await Services.initialize();

      await Services.close();

      expect(() => Services.billing.payment, throwsA(isA<ServicesNotInitializedError>()));
    });

    test('does nothing before a start', () async {
      await Services.close();

      expect(Journal.entries, isEmpty);
      expect(Services.isInitialized.value, isFalse);
    });

    test('lets a later call start again once the services are closed', () async {
      await Services.initialize();
      await Services.close();
      Journal.reset();

      await Services.initialize();

      expect(Services.isInitialized.value, isTrue);
      expect(Journal.entries.first, 'clock.init');
    });
  });

  group('Services.register', () {
    test('puts a fake in place of the service read as its interface', () {
      final fake = _FakePayment();
      var isReleased = false;

      Services.register<PaymentService>(service: fake, dispose: () => isReleased = true);

      expect(Services.billing.payment, same(fake));
      expect(Services.isInitialized.value, isFalse);
      return Services.close().then((_) => expect(isReleased, isTrue));
    });

    test('refuses the class of a service, which no getter returns', () {
      void register() => Services.register<PaymentServiceImpl>(service: PaymentServiceImpl(_NoClient(), _NoClock()));

      expect(register, throwsA(isA<ServiceNotRegistrableError>()));
    });

    test('refuses a second service read as the same type', () {
      Services.register<PaymentService>(service: _FakePayment());

      void again() => Services.register<PaymentService>(service: _FakePayment());

      expect(again, throwsA(isA<ServiceAlreadyRegisteredError>()));
    });

    test('keeps the start from creating a service over a fake', () async {
      Services.register<InvoiceService>(service: _FakeInvoice());

      final start = Services.initialize();

      await expectLater(start, throwsA(isA<ServiceAlreadyRegisteredError>()));
      expect(Journal.entries, isEmpty);
    });
  });

  group('startServicesForTest', () {
    group('within a test', () {
      test('starts the services', () async {
        await startServicesForTest(initialize: Services.initialize, close: Services.close);

        expect(Services.isInitialized.value, isTrue);
      });
    });

    test('stops them once that test ended', () {
      expect(Services.isInitialized.value, isFalse);
      expect(Journal.entries, isEmpty);
    });
  });
}

/// A client that is never called.
final class _NoClient implements HttpClient {
  @override
  String get agent => throw UnimplementedError();
}

/// A clock that is never read.
final class _NoClock implements ClockService {
  @override
  DateTime now() => throw UnimplementedError();
}

/// An invoice that is never issued.
final class _FakeInvoice implements InvoiceService {
  @override
  String issue(int cents) => throw UnimplementedError();
}
