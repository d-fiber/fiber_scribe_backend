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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';

/// A path of literal segments and `{parameters}`, such as
/// `users/{userId}/documents/{documentId}`.
///
/// Dart cannot make a forgotten segment a compile error, so the number of
/// arguments is checked at each call, and a wrong count throws at once with
/// the template in the message.
///
/// ```dart
/// final template = KeyTemplate.parse('users/{userId}/avatar');
/// template.render(['42']); // 'users/42/avatar'
/// template.render([]); // throws an ArgumentError
/// ```
@immutable
final class KeyTemplate {
  /// The template [source], made of [segments], taking [parameters].
  const KeyTemplate._(this.source, this.segments, this.parameters);

  /// The template written in [source], below [parent] when given.
  ///
  /// Throws an [ArgumentError] when a segment is neither a literal of
  /// lowercase letters, digits, dashes and underscores nor a `{parameter}`,
  /// when the template does not start with a literal, or when a parameter
  /// is already named by [parent] or earlier in [source].
  factory KeyTemplate.parse(String source, {KeyTemplate? parent}) {
    final segments = source.split('/');
    final parameters = <String>[...?parent?.parameters];
    for (final segment in segments) {
      if (_literal.hasMatch(segment)) continue;
      final match = _parameter.firstMatch(segment);
      if (match == null) {
        throw ArgumentError.value(
          source,
          'template',
          '"$segment" is neither a literal nor a {parameter}',
        );
      }
      if (parameters.contains(match[1])) {
        throw ArgumentError.value(
          source,
          'template',
          '{${match[1]}} is named twice',
        );
      }
      parameters.add(match[1]!);
    }
    if (!_literal.hasMatch(segments.first)) {
      throw ArgumentError.value(
        source,
        'template',
        'must start with a literal segment',
      );
    }
    return KeyTemplate._(
      parent == null ? source : '${parent.source}/$source',
      [...?parent?.segments, ...segments],
      List.unmodifiable(parameters),
    );
  }

  /// The form of a literal segment.
  static final RegExp _literal = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

  /// Whether [segment] is a literal segment, lowercase letters, digits,
  /// dashes or underscores, not starting with a dash or an underscore.
  ///
  /// ```dart
  /// KeyTemplate.isLiteral('avatar'); // true
  /// KeyTemplate.isLiteral('{userId}'); // false
  /// ```
  @internal
  static bool isLiteral(String segment) => _literal.hasMatch(segment);

  /// The form of a `{parameter}` segment, which captures its name.
  static final RegExp _parameter = RegExp(r'^\{([a-zA-Z][a-zA-Z0-9]*)\}$');

  /// The form of an argument, 1 to 200 unreserved URL characters.
  static final RegExp _argument = RegExp(r'^[A-Za-z0-9._~-]{1,200}$');

  /// The whole template, from the root.
  final String source;

  /// The segments, from the root.
  final List<String> segments;

  /// The parameters, in the order their arguments are passed.
  final List<String> parameters;

  /// The key this template gives with [arguments].
  ///
  /// Throws an [ArgumentError] for a wrong number of arguments, or an
  /// argument that is not 1 to 200 unreserved URL characters, or is `.` or
  /// `..`: such an argument would be normalized differently by each
  /// provider, or climb out of its folder.
  ObjectKey render(List<String> arguments) {
    if (arguments.length != parameters.length) {
      throw ArgumentError(
        '$source takes ${parameters.length} arguments '
        '(${parameters.join(', ')}), not ${arguments.length}',
      );
    }
    return ObjectKey(_filled(arguments).join('/'));
  }

  /// The folder of the keys whose first parameters [arguments] fill,
  /// ending with a slash: the segments up to the first parameter left
  /// unfilled.
  ///
  /// ```dart
  /// final template = KeyTemplate.parse('users/{userId}/documents/{documentId}');
  /// template.prefix(['42']); // 'users/42/documents/'
  /// template.prefix([]); // 'users/'
  /// ```
  ///
  /// Throws an [ArgumentError] for as many arguments as the template
  /// takes, or more, and for an argument [render] refuses.
  String prefix(List<String> arguments) {
    if (arguments.length >= parameters.length) {
      throw ArgumentError(
        '$source takes fewer than ${parameters.length} arguments for a '
        'folder (${parameters.join(', ')}), not ${arguments.length}',
      );
    }
    return '${_filled(arguments).join('/')}/';
  }

  /// The segments of this template up to the first parameter [arguments]
  /// do not fill, each parameter replaced by its argument.
  ///
  /// Throws an [ArgumentError] for an argument that is not 1 to 200
  /// unreserved URL characters, or is `.` or `..`.
  List<String> _filled(List<String> arguments) {
    for (final argument in arguments) {
      if (!_argument.hasMatch(argument) ||
          argument == '.' ||
          argument == '..') {
        throw ArgumentError.value(
          argument,
          'arguments',
          'must be 1 to 200 letters, digits, dots, dashes, underscores or tildes',
        );
      }
    }
    final filled = <String>[];
    var next = 0;
    for (final segment in segments) {
      if (_literal.hasMatch(segment)) {
        filled.add(segment);
      } else if (next < arguments.length) {
        filled.add(arguments[next++]);
      } else {
        break;
      }
    }
    return filled;
  }
}
