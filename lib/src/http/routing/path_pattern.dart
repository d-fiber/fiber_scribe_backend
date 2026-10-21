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

/// The path of a [ScribeRoute], compiled once, read as the engine reads
/// the pattern of a route.
///
/// The routes of a project are handed to the engine, which matches them
/// in Rust, and to [RouteTable] until scribe serves through it; both must
/// accept the same patterns and give the same values, or a route would
/// answer on one server and not the other. The rules are those of the
/// engine, which reads a pattern in `scribe/core/engine/src/routing/syntax.rs`
/// and matches a path with it in `pattern.rs`: `<name>` takes one
/// segment, not empty and without `/`; `<name|expression>` takes what the
/// expression takes, `<rest|.*>` the rest of the path, empty included; a
/// name is a letter or `_` followed by letters, digits and `_`, and appears
/// once; an expression has no capturing group of its own, and may hold
/// `<` and `>` as long as they balance. Text outside a parameter is matched
/// byte for byte, and the values stay percent-encoded as the path was
/// sent. An expression runs as a Dart expression here and a Rust one in
/// the engine, so one that leans on a feature only one of them has
/// matches differently: the routes scribe generates use `<name>` alone.
///
/// ```dart
/// final pattern = _PathPattern('/users/<id>/posts');
/// pattern.match('/users/ada/posts'); // [ada]
/// pattern.match('/users/ada'); // null
/// ```
final class _PathPattern {
  /// The pattern written [source].
  ///
  /// Throws an [ArgumentError] that names the fault, as the engine refuses
  /// the route: a pattern that does not start with `/`, a `<` or a `>`
  /// without its pair, a name that is not one, a name used twice, or an
  /// expression that does not compile or captures a group.
  factory _PathPattern(String source) {
    if (!source.startsWith('/')) {
      throw ArgumentError.value(source, 'pattern', 'must start with a slash');
    }
    final parts = _partsOf(source);
    final names = <String>[];
    for (final part in parts) {
      if (part case _Parameter(:final name, :final expression)) {
        if (!_isName(name)) {
          throw ArgumentError.value(
            source,
            'pattern',
            '"$name" is not a parameter name',
          );
        }
        if (names.contains(name)) {
          throw ArgumentError.value(source, 'pattern', '"$name" appears twice');
        }
        if (expression != null) _checkExpression(source, expression);
        names.add(name);
      }
    }
    final prefix = switch (parts.firstOrNull) {
      _Text(:final text) => text,
      _ => '',
    };
    final matcher = switch (parts) {
      [_Text()] => _Matcher.literal,
      [_Text(), _Parameter(expression: null)] => _Matcher.trailingSegment,
      [_Text(), _Parameter(expression: '.*')] => _Matcher.trailingRest,
      _ => _Matcher.expression,
    };
    return _PathPattern._(
      source,
      prefix,
      List.unmodifiable(names),
      matcher,
      matcher == _Matcher.expression ? _expressionOf(source, parts) : null,
    );
  }

  /// The pattern of the given parts, already checked.
  _PathPattern._(
    this.source,
    this._prefix,
    this.names,
    this._matcher,
    RegExp? expression,
  ) {
    if (expression != null) _expression = expression;
  }

  /// The pattern as the route wrote it.
  final String source;

  /// The text before the first parameter, the whole pattern when it has
  /// none.
  final String _prefix;

  /// The names of the parameters, in the order of the path.
  final List<String> names;

  /// How the rest of a path that starts with [_prefix] is read.
  final _Matcher _matcher;

  /// The anchored expression of a pattern [_Matcher.expression] reads,
  /// with one group per parameter; never set for the other matchers.
  late final RegExp _expression;

  /// Whether this pattern has no parameter, so that it matches its own
  /// text alone.
  bool get isLiteral => _matcher == _Matcher.literal;

  /// The values of the parameters when [path] matches, in the order of
  /// [names], or null.
  List<String>? match(String path) {
    if (!path.startsWith(_prefix)) return null;
    final rest = path.substring(_prefix.length);
    switch (_matcher) {
      case _Matcher.literal:
        return rest.isEmpty ? const [] : null;
      case _Matcher.trailingSegment:
        return rest.isNotEmpty && !rest.contains('/') ? [rest] : null;
      case _Matcher.trailingRest:
        return [rest];
      case _Matcher.expression:
        final found = _expression.firstMatch(path);
        if (found == null) return null;
        return [
          for (var group = 1; group <= found.groupCount; group++)
            found[group] ?? '',
        ];
    }
  }

  /// The texts and parameters of [source], in order.
  ///
  /// A parameter ends at the `>` that balances its `<`, so an expression
  /// can hold brackets of its own.
  static List<_PatternPart> _partsOf(String source) {
    final parts = <_PatternPart>[];
    var rest = source;
    while (rest.isNotEmpty) {
      final opening = rest.indexOf('<');
      final closingFirst = rest.indexOf('>');
      if (closingFirst != -1 && (opening == -1 || closingFirst < opening)) {
        throw ArgumentError.value(source, 'pattern', 'has a ">" without "<"');
      }
      if (opening == -1) {
        parts.add(_Text(rest));
        break;
      }
      if (opening > 0) parts.add(_Text(rest.substring(0, opening)));
      final end = _closing(rest, opening + 1);
      if (end == -1) {
        throw ArgumentError.value(source, 'pattern', 'has a "<" without ">"');
      }
      final inner = rest.substring(opening + 1, end);
      final bar = inner.indexOf('|');
      parts.add(
        bar == -1
            ? _Parameter(inner, null)
            : _Parameter(inner.substring(0, bar), inner.substring(bar + 1)),
      );
      rest = rest.substring(end + 1);
    }
    return parts;
  }

  /// The index of the `>` that closes the parameter whose text starts at
  /// [start] in [text], or -1 when none does.
  static int _closing(String text, int start) {
    var depth = 0;
    for (var index = start; index < text.length; index++) {
      switch (text[index]) {
        case '<':
          depth++;
        case '>' when depth == 0:
          return index;
        case '>':
          depth--;
      }
    }
    return -1;
  }

  /// Whether [name] is a letter or `_` followed by letters, digits and `_`,
  /// all of them ASCII.
  static bool _isName(String name) => _name.hasMatch(name);

  /// A parameter name, as the engine accepts it.
  static final _name = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  /// Refuses [expression], of the pattern [source], when it does not
  /// compile or captures a group, which would shift every parameter after
  /// it.
  static void _checkExpression(String source, String expression) {
    if (!_refusesExpression(expression)) return;
    throw ArgumentError.value(
      source,
      'pattern',
      'the expression "$expression" does not compile or captures a group',
    );
  }

  /// Whether [expression] does not compile or captures a group.
  static bool _refusesExpression(String expression) {
    try {
      return RegExp('^(?:$expression)|.*\$').firstMatch('')!.groupCount > 0;
    } on FormatException {
      return true;
    }
  }

  /// The anchored expression of [parts], the texts escaped and one group
  /// per parameter.
  static RegExp _expressionOf(String source, List<_PatternPart> parts) {
    final expression = StringBuffer('^');
    for (final part in parts) {
      switch (part) {
        case _Text(:final text):
          expression.write(RegExp.escape(text));
        case _Parameter(expression: null):
          expression.write('([^/]+)');
        case _Parameter(expression: final String inner):
          expression.write('((?:$inner))');
      }
    }
    expression.write(r'$');
    return RegExp(expression.toString());
  }
}

/// How a [_PathPattern] reads the rest of a path after its prefix, chosen
/// once so that most patterns match without an expression.
enum _Matcher {
  /// The pattern has no parameter: the path is the prefix.
  literal,

  /// The only parameter ends the pattern and takes one segment: what
  /// follows the prefix, not empty and without `/`.
  trailingSegment,

  /// The only parameter ends the pattern and takes the rest of the path,
  /// `<name|.*>`, empty included.
  trailingRest,

  /// Any other pattern: an anchored expression with one group per
  /// parameter.
  expression,
}

/// A piece of a [_PathPattern]: text matched as it is, or a parameter.
sealed class _PatternPart {
  /// A piece, for the subclasses.
  const _PatternPart();
}

/// Text between parameters, matched as it is written.
final class _Text extends _PatternPart {
  /// The text [text].
  const _Text(this.text);

  /// The text, such as `/users/`.
  final String text;
}

/// A parameter, `<name>` or `<name|expression>`.
final class _Parameter extends _PatternPart {
  /// The parameter [name], taking what [expression] takes, or one segment
  /// when it is null.
  const _Parameter(this.name, this.expression);

  /// The name the value is read by.
  final String name;

  /// The expression after `|`, or null for one segment.
  final String? expression;
}
