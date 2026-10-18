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

/// The topics a realtime route subscribes a client to.
library;

import 'package:meta/meta.dart';

/// The form of a topic name: lower-case letters, digits and dashes.
final _name = RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$');

/// The form of a topic key: letters, digits, `_`, `.`, `@` and `-`.
final _key = RegExp(r'^[A-Za-z0-9_.@-]{1,128}$');

/// What a client listens to: a [name], such as `todo`, and an optional
/// [key] that narrows it, such as the identifier of one todo.
///
/// A `Subscription` route returns the topics a client may follow, and
/// `RealtimeClient.publish` sends an event to every client following one; a
/// `RealtimeClient` family builds its topics with `RealtimeClient.topic`.
/// The forms are narrow so a topic reads the same in a URL, a log line
/// and a Valkey channel, where its [id] is a suffix: a name has no colon,
/// so `todo:7` cannot be mistaken for another name and key.
///
/// ```dart
/// Topic('todo', '7').id; // todo:7
/// Topic('todos').id; // todos
/// ```
@immutable
base class Topic {
  /// The topic [name], narrowed to [key] when given.
  ///
  /// Throws an [ArgumentError] when [name] is not lower-case letters,
  /// digits and dashes, up to 64 characters, or [key] is not letters,
  /// digits, `_`, `.`, `@` and `-`, up to 128 characters.
  Topic(this.name, [this.key]) {
    checkName(name);
    final key = this.key;
    if (key != null && !_key.hasMatch(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Expected letters, digits, _, ., @ and -, up to 128 characters',
      );
    }
  }

  /// Throws an [ArgumentError] when [name] is not lower-case letters,
  /// digits and dashes, up to 64 characters, the form of a topic name.
  ///
  /// A `RealtimeClient` family checks its name with it when it is declared, long
  /// before it builds its first topic.
  ///
  /// ```dart
  /// Topic.checkName('todos'); // returns
  /// Topic.checkName('To Do'); // throws
  /// ```
  @internal
  static void checkName(String name) {
    if (!_name.hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'Expected lower-case letters, digits and dashes, up to 64 characters',
      );
    }
  }

  /// Whether [key] has the form of a topic key: letters, digits, `_`, `.`,
  /// `@` and `-`, up to 128 characters.
  ///
  /// The realtime of a table checks the value of a row with it before it
  /// builds the topic of that value, and skips a value of another form.
  ///
  /// ```dart
  /// Topic.isKey('7'); // true
  /// Topic.isKey('a b'); // false
  /// ```
  @internal
  static bool isKey(String key) => _key.hasMatch(key);

  /// Whether [name] is the name of a topic, lower-case letters, digits and
  /// dashes, up to 64 characters.
  @internal
  static bool isName(String name) => _name.hasMatch(name);

  /// What the topic is about, such as `todo`.
  final String name;

  /// What narrows it, such as `7`, or null for the whole [name].
  final String? key;

  /// The name and the key joined by a colon, or the name alone: the event
  /// name a client receives.
  String get id => key == null ? name : '$name:$key';

  @override
  bool operator ==(Object other) => other is Topic && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}
