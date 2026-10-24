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

/// An email address, with the name shown beside it when it has one.
///
/// An address reaches the headers of a message, where a line break or a
/// stray `<` would add a header or a recipient of the attacker's choice. A
/// `MailAddress` is checked once, when it is built, so that every header
/// written from it is safe, and every function that takes one can trust it.
///
/// It holds a plain address of at most 254 characters, and an optional name
/// of 1 to 200 characters without line breaks, `<`, `>`, `"` or control
/// characters.
/// Two addresses are equal when both their address and their name are.
///
/// An address is built from known parts, parsed from a header, or tried on
/// text that may not be one.
///
/// ```dart
/// MailAddress('ada@example.com', name: 'Ada Lovelace');
/// MailAddress.parse('Ada Lovelace <ada@example.com>');
/// MailAddress.tryParse(input) ?? fallback;  // for text that may not be an address
/// ```
@immutable
final class MailAddress {
  /// The address [email], shown as [name] when given.
  ///
  /// Throws an [ArgumentError] when either could break out of its header.
  MailAddress(String email, {this.name}) : email = email.trim() {
    switch (_problem(this.email, name)) {
      case final String problem:
        throw ArgumentError(problem);
      case null:
        break;
    }
  }

  /// The address in [text], `Name <address>` or a bare address.
  ///
  /// Throws an [ArgumentError] when [text] is neither.
  factory MailAddress.parse(String text) {
    final (email, name) = _split(text);
    return MailAddress(email, name: name);
  }

  /// The address in [text], `Name <address>` or a bare address, or null
  /// when it is not one.
  static MailAddress? tryParse(String text) {
    final (email, name) = _split(text);
    return _problem(email.trim(), name) == null
        ? MailAddress(email, name: name)
        : null;
  }

  /// [text] split into its address and its name: the parts of `Name <address>`,
  /// or [text] alone with no name.
  static (String, String?) _split(String text) {
    final match = RegExp(r'^\s*(.*?)\s*<([^<>]+)>\s*$').firstMatch(text);
    if (match == null) return (text, null);
    final name = match[1]!;
    return (match[2]!, name.isEmpty ? null : name);
  }

  /// What makes [email] and [name] unusable in a header, or null when nothing
  /// does.
  static String? _problem(String email, String? name) {
    if (email.length > 254 || !_email.hasMatch(email)) {
      return 'The email is not a plain address.';
    }
    if (name != null &&
        (name.isEmpty || name.length > 200 || _unsafeName.hasMatch(name))) {
      return 'The name must be 1 to 200 characters without line breaks, <, > or ".';
    }
    return null;
  }

  /// A plain address: a local part of the characters RFC 5322 allows without
  /// quotes, the apostrophe of `o'brien@example.com` among them, at a domain
  /// of labels of letters, digits and dashes.
  ///
  /// Only ASCII passes: an address in another script, `ada@exämple.com`,
  /// needs the SMTPUTF8 extension, which scribe does not ask of a server, so
  /// its domain is given in its ASCII form, `ada@xn--exmple-cua.com`.
  static final RegExp _email = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$",
  );

  /// A character a name must not hold: a line break, an angle bracket, a double
  /// quote or a control character, any of which could leave its header.
  static final RegExp _unsafeName = RegExp(r'[\r\n<>"\x00-\x1f\x7f]');

  /// The address itself, without the name.
  final String email;

  /// The name shown beside the address, or null.
  final String? name;

  /// The domain of the address, which names a message identifier.
  String get domain => email.substring(email.indexOf('@') + 1);

  @override
  bool operator ==(Object other) =>
      other is MailAddress && other.email == email && other.name == name;

  @override
  int get hashCode => Object.hash(email, name);

  @override
  String toString() => name == null ? email : '$name <$email>';
}
