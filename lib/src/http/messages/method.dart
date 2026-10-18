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

/// A method of an HTTP request that scribe routes.
///
/// A request sent with another method, such as `TRACE` or `CONNECT`, is
/// answered 405 by a router before any route sees it.
///
/// ```dart
/// if (context.request.method != HttpMethod.post) {
///   return Response(statusCode: HttpStatus.methodNotAllowed);
/// }
/// ```
enum HttpMethod {
  /// `DELETE`, which removes a resource.
  delete('DELETE'),

  /// `GET`, which reads a resource.
  get('GET'),

  /// `HEAD`, which reads the headers `GET` would send, without the body.
  head('HEAD'),

  /// `OPTIONS`, which asks what a resource accepts.
  options('OPTIONS'),

  /// `PATCH`, which changes part of a resource.
  patch('PATCH'),

  /// `POST`, which creates a resource or runs an action.
  post('POST'),

  /// `PUT`, which replaces a resource.
  put('PUT');

  /// The method whose name on the wire is [value].
  const HttpMethod(this.value);

  /// The method whose name on the wire is [value], exactly as it is sent,
  /// or null for a method scribe does not route.
  ///
  /// The comparison keeps the case: HTTP methods are case-sensitive, so
  /// `get` is not `GET`.
  ///
  /// ```dart
  /// HttpMethod.tryParse('POST'); // HttpMethod.post
  /// HttpMethod.tryParse('TRACE'); // null
  /// ```
  static HttpMethod? tryParse(String value) {
    for (final method in values) {
      if (method.value == value) return method;
    }
    return null;
  }

  /// The name of this method as it is sent, upper case.
  final String value;
}
