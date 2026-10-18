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

/// A path pattern of a [Router], compiled once into a regular expression
/// and the names of its parameters.
///
/// `<name>` matches one segment, `<name|regexp>` what the expression
/// matches; everything else matches itself.
///
/// ```dart
/// final pattern = _RoutePattern('/users/<id|[0-9]+>');
/// pattern.match('/users/42'); // {id: 42}
/// pattern.match('/users/ada'); // null
/// ```
final class _RoutePattern {
  /// The pattern of [route].
  ///
  /// Throws an [ArgumentError] when [route] does not start with a slash, or
  /// when the expression of a parameter captures a group, which would
  /// shift every parameter after it.
  factory _RoutePattern(String route) {
    if (!route.startsWith('/')) {
      throw ArgumentError.value(
        route,
        'route',
        'expected route to start with a slash',
      );
    }
    final names = <String>[];
    final expression = StringBuffer('^');
    final literal = StringBuffer();
    String? lastParameter;
    var textAfterParameter = false;
    for (final part in _parser.allMatches(route)) {
      expression.write(RegExp.escape(part[1]!));
      if (names.isEmpty) literal.write(part[1]);
      if (names.isNotEmpty && part[1]!.isNotEmpty) textAfterParameter = true;
      final name = part[2];
      if (name == null) continue;
      final parameter = part[3];
      if (parameter != null && _captures(parameter)) {
        throw ArgumentError.value(
          route,
          'route',
          'expression for "$name" is capturing',
        );
      }
      names.add(name);
      lastParameter = parameter ?? _segment;
      expression.write('($lastParameter)');
    }
    expression.write(r'$');
    return _RoutePattern._(
      route,
      RegExp(expression.toString()),
      names,
      literal.toString(),
      names.length == 1 && !textAfterParameter
          ? _TrailingParameter.of(lastParameter!)
          : null,
    );
  }

  /// The pattern written [source], already compiled, whose text before its
  /// first parameter is [_literal], and whose only parameter is of the kind
  /// [_trailing] when it ends the pattern and is one of the two common
  /// kinds.
  _RoutePattern._(
    this.source,
    this._expression,
    this.names,
    this._literal,
    this._trailing,
  );

  /// The expression of a parameter written without one, which matches one
  /// segment.
  static const _segment = '[^/]+';

  /// What splits a route into a literal part and an optional `<name>` or
  /// `<name|regexp>` parameter after it.
  static final _parser = RegExp(r'([^<]*)(?:<([^>|]+)(?:\|([^>]*))?>)?');

  /// The route as it was written, such as `/users/<id>`, which names the
  /// route in the metrics of the server ([MatchedRoute]).
  final String source;

  /// The text of the route before its first parameter, the whole route
  /// when it has none, which every path it matches starts with.
  final String _literal;

  /// The compiled pattern, anchored at both ends.
  final RegExp _expression;

  /// The names of the parameters, in path order.
  final List<String> names;

  /// The kind of the only parameter of this pattern when it ends it and
  /// [match] can read it without the expression, or null.
  final _TrailingParameter? _trailing;

  /// The parameters [path] gives this pattern by name, or null when [path]
  /// does not match it.
  ///
  /// A path that does not start with [_literal] is refused without the
  /// expression, and a route without parameters is a plain comparison: a
  /// router tries its routes in order, so a request for its last route
  /// would otherwise run one expression per route ahead of it. Both are
  /// exact, since the expression is anchored, case-sensitive and begins
  /// with that literal. A pattern whose only parameter ends it, one segment
  /// as in `/users/<id>` or the rest of the path as the pattern of a
  /// mount, takes what follows the literal without the expression either.
  Map<String, String>? match(String path) {
    if (!path.startsWith(_literal)) return null;
    if (names.isEmpty) return path.length == _literal.length ? {} : null;
    if (_trailing case final trailing?) {
      final value = path.substring(_literal.length);
      return trailing.admits(value) ? {names.first: value} : null;
    }
    final match = _expression.firstMatch(path);
    if (match == null) return null;
    return {
      for (var index = 0; index < names.length; index++)
        names[index]: match[index + 1]!,
    };
  }

  /// Whether the regular expression [expression] defines a capturing
  /// group.
  static bool _captures(String expression) {
    return RegExp('^(?:$expression)|.*\$').firstMatch('')!.groupCount > 0;
  }
}

/// The two kinds of a parameter ending a pattern that [_RoutePattern]
/// matches without its expression.
enum _TrailingParameter {
  /// One segment, `<id>`: what `[^/]+` matches, text without a slash.
  segment,

  /// The rest of the path, `<rest|[^]*>`, as a mount captures it: any
  /// text, empty included.
  rest;

  /// The kind of a parameter whose expression is [expression], or null
  /// when it is neither.
  static _TrailingParameter? of(String expression) => switch (expression) {
    _RoutePattern._segment => segment,
    '[^]*' => rest,
    _ => null,
  };

  /// Whether [value], all that follows the literal of a path, is what a
  /// parameter of this kind matches.
  bool admits(String value) => switch (this) {
    segment => value.isNotEmpty && !value.contains('/'),
    rest => true,
  };
}
