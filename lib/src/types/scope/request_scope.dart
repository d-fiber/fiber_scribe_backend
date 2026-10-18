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

import 'package:scribe/src/types/scope/caller.dart';

/// What belongs to the request being served, reachable without passing it on.
///
/// A scope is carried by a `Zone`: the generated server opens one per
/// request with `requestScope()`, and everything that runs inside, down to a
/// database query, reads [current]. Outside a request, such as in a queue job or a cron,
/// [current] is `null`, and code that writes rows owned by someone must carry
/// the owner itself.
///
/// ```dart
/// final scope = RequestScope.current;
/// log.info('served', fields: {'caller': '${scope?.caller}'});
/// ```
final class RequestScope {
  /// A scope for the request [requestId], coming from [ip], sent by the
  /// client that calls itself [userAgent].
  RequestScope({required this.requestId, this.ip, this.userAgent});

  /// The key the scope is stored under in its zone, private so that no one
  /// else can set it.
  static final Object _key = Object();

  /// The identifier of the request, repeated on every log line it writes.
  final String requestId;

  /// The address the request came from, when it can be trusted.
  final String? ip;

  /// The `User-Agent` the request announced, cut to 256 characters, or null
  /// when it sent none.
  ///
  /// The client writes what it likes there: it is a hint to show a person,
  /// such as the browser of a session, never a proof of anything.
  final String? userAgent;

  /// The proven caller, null until [identify] runs.
  Caller? _caller;

  /// What the request spent, by name.
  final Map<String, num> _tallies = {};

  /// Who is making the request, [Caller.anonymous] until [identify] runs.
  Caller get caller => _caller ?? Caller.anonymous;

  /// Whether [identify] already ran for this request.
  bool get isIdentified => _caller != null;

  /// The scope of the request being served, or `null` outside a request.
  static RequestScope? get current => Zone.current[_key] as RequestScope?;

  /// Runs [body] inside [scope], and returns what it returns.
  static R run<R>(RequestScope scope, R Function() body) =>
      runZoned(body, zoneValues: {_key: scope});

  /// What the request spent, by name, such as `db_queries` and `db_ms`,
  /// which the access log writes on its line.
  Map<String, num> get tallies => Map.unmodifiable(_tallies);

  /// Adds [amount] to the tally [name] of this request.
  void tally(String name, num amount) =>
      _tallies.update(name, (total) => total + amount, ifAbsent: () => amount);

  /// Records [caller] as the proven caller of this request.
  ///
  /// The authentication middleware of scribe calls it once, when it proved a
  /// user that is a [Caller], so a refused request keeps no account. A
  /// second call throws a [StateError]: who is calling does not change
  /// during a request.
  void identify(Caller caller) {
    if (_caller != null) {
      throw StateError('The caller of a request is identified once.');
    }
    _caller = caller;
  }
}
