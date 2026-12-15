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

/// Helpers to test the routes of a scribe project without a server: a
/// request context to call a route with, and matchers of what it returns.
///
/// `TestRequestContext` builds the context and provides the doubles of
/// what the route reads; `isOk`, `isNotFound`, `hasStatus` and their
/// siblings match the status of a `Result`; `expectBody` and `expectJsonBody` check a body;
/// `expectNotAllowedMethods` checks the methods a route refuses.
///
/// ```dart
/// test('GET / says welcome', () async {
///   final context = TestRequestContext(path: '/');
///   final result = await Welcome().call(context.context, null);
///   expect(result, isOk);
///   expectBody(result, 'Welcome to scribe!');
/// });
/// ```
library;

export 'package:fiber_scribe_services/testing.dart';

export 'src/testing/context_double.dart' show TestRequestContext;
export 'src/testing/matchers/body.dart' show expectBody, expectJsonBody;
export 'src/testing/matchers/methods.dart' show expectNotAllowedMethods;
export 'src/testing/matchers/status.dart';
