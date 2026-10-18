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

/// The shape of a name the code declares and a service keeps: lowercase
/// letters, digits and dashes, starting with a letter, between two lengths.
///
/// A queue, a cron and a deferred subscriber are named in the code and
/// their names end up in keys of Valkey, names of topics, or queued
/// messages, where an uppercase letter, a space or a dot is refused or read
/// differently by one service or another. One rule written once keeps the
/// three alike, and only their lengths differ, set by the service that
/// keeps the name.
///
/// A declaration checks its name in its constructor, and [accepts] serves
/// one that adds a rule of its own, such as a queue refusing the dead-letter
/// suffix.
///
/// ```dart
/// const rule = NameRule(min: 3, max: 63);
/// rule.check('daily-digest'); // 'daily-digest'
/// rule.check('Daily Digest'); // throws an ArgumentError
/// ```
final class NameRule {
  /// The rule of names of [min] to [max] characters.
  const NameRule({required this.min, required this.max});

  /// The fewest characters a name has.
  final int min;

  /// The most characters a name has, the limit of the service that keeps it.
  final int max;

  /// The characters of a name: a lowercase letter, then lowercase letters,
  /// digits or dashes.
  static final RegExp _shape = RegExp(r'^[a-z][a-z0-9-]*$');

  /// The rule in words, for the message of an error that refuses a name.
  String get description =>
      '$min to $max lowercase letters, digits or dashes, starting with a '
      'letter';

  /// Whether [name] follows this rule.
  bool accepts(String name) =>
      name.length >= min && name.length <= max && _shape.hasMatch(name);

  /// Answers [name], or throws an [ArgumentError] naming [description]
  /// when it does not follow this rule.
  String check(String name) {
    if (!accepts(name)) {
      throw ArgumentError.value(name, 'name', 'must be $description');
    }
    return name;
  }
}
