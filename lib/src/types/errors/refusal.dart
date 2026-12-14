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

/// The refusals a route answers with when it cannot do what it was asked.
library;

import 'dart:convert';

import 'package:engine/kit.dart' show refusalAnswer;
import 'package:meta/meta.dart';

/// What kind of refusal a [Refusal] is, and the status it answers with.
///
/// The kinds are few on purpose: a client needs to know whether to fix
/// its request, ask for access, retry later or give up, not which line
/// refused it. Each kind keeps its status, so the same refusal answers the
/// same way from every route.
enum RefusalKind {
  /// The caller proved none of the callers the route allows, 401.
  unauthenticated(401),

  /// What the request names does not exist, 404.
  missing(404),

  /// The caller may not do this, 403.
  denied(403),

  /// The request clashes with the current state, such as a name already
  /// taken, 409.
  conflict(409),

  /// The request itself is wrong, such as a field of the wrong type, 400.
  invalid(400),

  /// The request carries more than the route accepts, 413.
  tooLarge(413),

  /// The caller made more calls than the route allows, 429.
  tooManyRequests(429),

  /// What the route depends on is down for now, 503.
  unavailable(503);

  /// The kind answering [statusCode].
  const RefusalKind(this.statusCode);

  /// The HTTP status this kind answers with.
  final int statusCode;
}

/// Why a route refuses a request, with the sentence the client reads.
///
/// A route returns one inside a `Failure`, or throws it from anywhere
/// below its `call`: both answer the status of [kind] and the JSON body of
/// [toJson], so a helper deep in a project can refuse without threading a
/// result back up. Any other exception stays a 500.
///
/// ```dart
/// return const Failure(Refusal.missing('No todo numbered 7.'));
/// // 404 {"error":{"kind":"missing","message":"No todo numbered 7."}}
///
/// throw const Refusal.invalid('Expected a title.', field: 'title');
/// // 400 {"error":{"kind":"invalid","message":"...","field":"title"}}
/// ```
final class Refusal implements Exception {
  /// The refusal of [kind] saying [message], about [field] when given.
  const Refusal._(this.kind, this.message, {this.field, this.retryAfter});

  /// The refusal of the kind named [kind], as `engine_kit` names it, with
  /// [message]; for a refusal the kit decides, such as the one a SQLSTATE
  /// stands for.
  @internal
  Refusal.ofKind(String kind, String message) : this._(RefusalKind.values.byName(kind), message);

  /// A refusal because the caller proved none of the callers the route
  /// allows, 401.
  const Refusal.unauthenticated(String message) : this._(RefusalKind.unauthenticated, message);

  /// A refusal because what the request names does not exist, 404.
  const Refusal.missing(String message) : this._(RefusalKind.missing, message);

  /// A refusal because the caller may not do this, 403.
  const Refusal.denied(String message) : this._(RefusalKind.denied, message);

  /// A refusal because the request clashes with the current state, 409.
  const Refusal.conflict(String message) : this._(RefusalKind.conflict, message);

  /// A refusal because the request is wrong, 400, naming the [field] at
  /// fault when there is one.
  const Refusal.invalid(String message, {String? field}) : this._(RefusalKind.invalid, message, field: field);

  /// A refusal because the request carries too much, 413.
  const Refusal.tooLarge(String message) : this._(RefusalKind.tooLarge, message);

  /// A refusal because the caller made more calls than the route allows,
  /// 429, telling it to come back after [retryAfter] when given.
  const Refusal.tooManyRequests(String message, {Duration? retryAfter})
    : this._(RefusalKind.tooManyRequests, message, retryAfter: retryAfter);

  /// A refusal because what the route depends on is down for now, 503,
  /// telling the caller to come back after [retryAfter] when given.
  const Refusal.unavailable(String message, {Duration? retryAfter})
    : this._(RefusalKind.unavailable, message, retryAfter: retryAfter);

  /// What kind of refusal this is, which gives its status.
  final RefusalKind kind;

  /// The sentence the client reads, written for a person.
  final String message;

  /// The field of the request at fault, or null when the refusal is not
  /// about one field.
  final String? field;

  /// How long the caller waits before trying again, which its response
  /// carries in `Retry-After`, or null when the refusal does not say.
  ///
  /// Only a 429 or a 503 carries one: a client, and the retry of a
  /// generated SDK, waits that long rather than guessing.
  ///
  /// ```dart
  /// throw Refusal.tooManyRequests('Too many attempts.', retryAfter: wait);
  /// ```
  final Duration? retryAfter;

  /// This refusal as the body of its response, as `engine_kit` writes it.
  Map<String, Object?> toJson() =>
      jsonDecode(refusalAnswer(kind.name, message, field: field).body) as Map<String, Object?>;

  @override
  String toString() => 'Refusal.${kind.name}: $message';
}
