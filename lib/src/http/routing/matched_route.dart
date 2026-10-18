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

part of '../runtime.dart';

/// The pattern of the route that answered a request, written by the
/// routers it went through, mount prefixes included.
///
/// A metric labelled by the raw path would keep one series per identifier
/// a client sends, and a label guessed from the path cannot tell a folder
/// named `v1` from a value. The router knows the pattern it matched, so
/// `requestMetrics()` opens a record around the handler with [recordIn],
/// every [Router] the request passes through writes into it, and the
/// middleware reads [pattern] once the response is known. Outside a
/// record, a router writes nothing, at the cost of one zone lookup.
///
/// A mount adds its prefix while its handler runs and takes it back after,
/// so a mounted router that answers 404 and lets the outer router try its
/// next route leaves no prefix behind. The route that answered last
/// writes last, so [pattern] names the route whose response the request
/// got.
///
/// ```dart
/// final record = MatchedRoute();
/// await record.recordIn(() => router(context)); // GET /api/todos/7
/// record.pattern; // /api/todos/<id>
/// ```
final class MatchedRoute {
  /// A record no router has written to yet.
  MatchedRoute();

  /// The key the record is stored under in its zone, private so that only
  /// [recordIn] sets it.
  static final Object _key = Object();

  /// The prefixes of the mounts the request is inside, joined, without a
  /// trailing slash; empty outside every mount.
  String _prefix = '';

  /// The pattern of the route that last answered, or null when no route
  /// matched.
  String? _pattern;

  /// The pattern of the route that answered the request, such as
  /// `/api/todos/<id>`, or null when no route of a [Router] matched it, as
  /// for a file of `public/` or a handler that is not a router.
  String? get pattern => _pattern;

  /// Runs [body] with this record as the one the routers inside write to,
  /// and returns what it returns.
  R recordIn<R>(R Function() body) => runZoned(body, zoneValues: {_key: this});

  /// The record of the request being served, or null outside [recordIn].
  static MatchedRoute? get _current => Zone.current[_key] as MatchedRoute?;

  /// Notes that the route written [route] answers, below the mounts the
  /// request is inside.
  void _matched(String route) => _pattern = '$_prefix$route';

  /// Runs [body] inside the mount written [prefix], so the routes it
  /// matches carry the prefix, and leaves the mount once it answered.
  Future<Response> _inside(
    String prefix,
    FutureOr<Response> Function() body,
  ) async {
    final outer = _prefix;
    final trimmed = prefix.endsWith('/')
        ? prefix.substring(0, prefix.length - 1)
        : prefix;
    _prefix = '$outer$trimmed';
    try {
      return await body();
    } finally {
      _prefix = outer;
    }
  }
}
