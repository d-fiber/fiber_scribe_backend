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

import 'package:meta/meta.dart';
import 'package:scribe/scribe.dart';
import 'package:scribe/src/testing/context_double.dart';
import 'package:scribe/src/testing/matchers/status.dart';
import 'package:test/test.dart';

/// Expects [handler] to answer 405 to every method but [allowedMethods].
///
/// [contextBuilder] builds the context of a request sent with a given
/// method, so the test controls everything else about it.
///
/// ```dart
/// await expectNotAllowedMethods(
///   Endpoints([TodoGet(), TodoPost()]).call,
///   contextBuilder: (method) => TestRequestContext(path: '/', method: method),
///   allowedMethods: [HttpMethod.get, HttpMethod.head, HttpMethod.post],
/// );
/// ```
@experimental
Future<void> expectNotAllowedMethods(
  FutureOr<Response> Function(RequestContext context) handler, {
  required TestRequestContext Function(HttpMethod method) contextBuilder,
  required List<HttpMethod> allowedMethods,
}) async {
  for (final method in HttpMethod.values) {
    if (allowedMethods.contains(method)) continue;
    final response = await handler(contextBuilder(method).context);
    expect(response, isMethodNotAllowed, reason: '${method.value} is allowed');
  }
}
