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

import 'dart:io';

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

/// Matches a [Response] whose status is 405, the method is not allowed.
Matcher get isMethodNotAllowed => hasStatus(HttpStatus.methodNotAllowed);

/// Matches a [Response] whose status is 500, the server failed.
Matcher get isInternalServerError => hasStatus(HttpStatus.internalServerError);

/// Matches a [Response] whose status is 403, forbidden.
Matcher get isForbidden => hasStatus(HttpStatus.forbidden);

/// Matches a [Response] whose status is 401, unauthorized.
Matcher get isUnauthorized => hasStatus(HttpStatus.unauthorized);

/// Matches a [Response] whose status is 404, not found.
Matcher get isNotFound => hasStatus(HttpStatus.notFound);

/// Matches a [Response] whose status is 201, created.
Matcher get isCreated => hasStatus(HttpStatus.created);

/// Matches a [Response] whose status is 400, a bad request.
Matcher get isBadRequest => hasStatus(HttpStatus.badRequest);

/// Matches a [Response] whose status is 200, ok.
Matcher get isOk => hasStatus(HttpStatus.ok);

/// Matches a [Response] whose status is 202, accepted.
Matcher get isAccepted => hasStatus(HttpStatus.accepted);

/// Matches a [Response] whose status is 204, no content.
Matcher get isNoContent => hasStatus(HttpStatus.noContent);

/// Matches a [Response] whose status is 301, moved permanently.
Matcher get isMovedPermanently => hasStatus(HttpStatus.movedPermanently);

/// Matches a [Response] whose status is 302, found.
Matcher get isFound => hasStatus(HttpStatus.found);

/// Matches a [Response] whose status is 303, see other.
Matcher get isSeeOther => hasStatus(HttpStatus.seeOther);

/// Matches a [Response] whose status is 304, not modified.
Matcher get isNotModified => hasStatus(HttpStatus.notModified);

/// Matches a [Response] whose status is 409, a conflict.
Matcher get isConflict => hasStatus(HttpStatus.conflict);

/// Matches a [Response] whose status is 501, not implemented.
Matcher get isNotImplemented => hasStatus(HttpStatus.notImplemented);

/// Matches a [Response] whose status is 503, the service is unavailable.
Matcher get isServiceUnavailable => hasStatus(HttpStatus.serviceUnavailable);

/// Matches a [Response] whose status is 502, a bad gateway.
Matcher get isBadGateway => hasStatus(HttpStatus.badGateway);

/// Matches a [Response] whose status is 504, a gateway timeout.
Matcher get isGatewayTimeout => hasStatus(HttpStatus.gatewayTimeout);

/// Matches a [Response] whose status is 408, a request timeout.
Matcher get isRequestTimeout => hasStatus(HttpStatus.requestTimeout);

/// Matches a [Response] whose status is 429, too many requests.
Matcher get isTooManyRequests => hasStatus(HttpStatus.tooManyRequests);

/// Matches a [Response] whose status is 406, not acceptable.
Matcher get isNotAcceptable => hasStatus(HttpStatus.notAcceptable);

/// Matches a [Response] whose status is 412, a precondition failed.
Matcher get isPreconditionFailed => hasStatus(HttpStatus.preconditionFailed);

/// Matches a [Response] whose status is 413, the body is too large.
Matcher get isRequestEntityTooLarge =>
    hasStatus(HttpStatus.requestEntityTooLarge);

/// Matches a [Response] whose status is 415, an unsupported media type.
Matcher get isUnsupportedMediaType =>
    hasStatus(HttpStatus.unsupportedMediaType);

/// Matches a [Response] whose status is 416, the range cannot be satisfied.
Matcher get isRequestedRangeNotSatisfiable =>
    hasStatus(HttpStatus.requestedRangeNotSatisfiable);

/// Matches a [Response] whose status is 417, an expectation failed.
Matcher get isExpectationFailed => hasStatus(HttpStatus.expectationFailed);

/// Matches a [Response] whose status is 424, a failed dependency.
Matcher get isFailedDependency => hasStatus(HttpStatus.failedDependency);

/// Matches a [Response] whose status is 426, an upgrade is required.
Matcher get isUpgradeRequired => hasStatus(HttpStatus.upgradeRequired);

/// Matches a [Response] whose status is 428, a precondition is required.
Matcher get isPreconditionRequired =>
    hasStatus(HttpStatus.preconditionRequired);

/// Matches a [Response] whose status is 431, the headers are too large.
Matcher get isRequestHeaderFieldsTooLarge =>
    hasStatus(HttpStatus.requestHeaderFieldsTooLarge);

/// Matches a [Response] whose status is 451, unavailable for legal reasons.
Matcher get isUnavailableForLegalReasons =>
    hasStatus(HttpStatus.unavailableForLegalReasons);

/// Matches a [Response] whose status is [statusCode].
///
/// ```dart
/// expect(response, hasStatus(418));
/// ```
Matcher hasStatus(int statusCode) => _HasStatus(statusCode);

/// A matcher of the status of a [Response] or of the response of any
/// other [Result], the one class behind
/// [hasStatus] and every named status getter.
///
/// Each getter such as [isOk] is a [_HasStatus] of a fixed code, so a
/// failing match always describes itself the same way: `status code is N`
/// for a result of another status, `is not a Result` for anything else.
final class _HasStatus extends Matcher {
  /// The matcher of a response of status [_statusCode].
  const _HasStatus(this._statusCode);

  /// The status expected.
  final int _statusCode;

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) {
    return item is Result && item.toResponse().statusCode == _statusCode;
  }

  @override
  Description describe(Description description) {
    return description.add('status code is $_statusCode');
  }

  @override
  Description describeMismatch(
    Object? item,
    Description mismatchDescription,
    Map<Object?, Object?> matchState,
    bool verbose,
  ) {
    return switch (item) {
      final Result result => mismatchDescription.add(
        'status code is ${result.toResponse().statusCode}',
      ),
      _ => mismatchDescription.add('is not a Result'),
    };
  }
}
