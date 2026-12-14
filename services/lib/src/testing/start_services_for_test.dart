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

import 'package:test/test.dart';

/// Starts the services of a project for one test with [initialize], the
/// generated `ScribeServices.initialize`, and stops them with [close],
/// the generated `ScribeServices.close`, once the test ends.
///
/// ```dart
/// test('an invoice carries the total of its order', () async {
///   await startServicesForTest(initialize: ScribeServices.initialize, close: ScribeServices.close);
///
///   final invoice = await Services.billing.invoice.issue(order);
///
///   expect(invoice.total, order.total);
/// });
/// ```
///
/// A test that replaces a service with a fake does not start the services
/// over it: it registers its fakes with `Services.register<T>()` and calls
/// `Services.dispose` once it ends.
Future<void> startServicesForTest({
  required Future<void> Function() initialize,
  required Future<void> Function() close,
}) async {
  addTearDown(close);
  await initialize();
}
