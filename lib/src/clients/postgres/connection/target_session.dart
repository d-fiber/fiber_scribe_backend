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

import 'package:scribe/src/types/errors/programming_error.dart';

/// The kind of server a connection accepts, the `target_session_attrs` of
/// an address that names several hosts.
///
/// A managed Postgres with a standby is reached by two or more hosts, and
/// which one takes writes changes when the standby is promoted. Naming them
/// all, with the kind of session each connection needs, lets a new
/// connection skip a host that is down or no longer takes writes, instead
/// of failing until the address is changed by hand. The values and their
/// meaning are those of libpq, so an address written for `psql` reads the
/// same here.
///
/// A new connection checks the session of its host once, when it opens,
/// with one query; [any], the default, checks nothing and costs nothing.
///
/// ```dart
/// TargetSession.parse('read-write', variable: 'DATABASE_URL')
///     .accepts(inRecovery: false, readOnly: false); // true
/// ```
enum TargetSession {
  /// Any server that answers, the default.
  any('any'),

  /// A server whose sessions take writes, `transaction_read_only` off.
  readWrite('read-write'),

  /// A server whose sessions refuse writes, `transaction_read_only` on.
  readOnly('read-only'),

  /// A server that is not in recovery, the primary.
  primary('primary'),

  /// A server in recovery, a standby.
  standby('standby'),

  /// A standby when one of the hosts is, any server otherwise.
  preferStandby('prefer-standby');

  /// A kind written [name] in an address.
  const TargetSession(this.name);

  /// The kind in [value], the `target_session_attrs` of an address, [any]
  /// when null.
  ///
  /// Throws a [ConfigurationError] naming [variable], the variable the
  /// address comes from, for a value libpq does not know.
  static TargetSession parse(String? value, {required String variable}) {
    if (value == null) return any;
    for (final target in values) {
      if (target.name == value) return target;
    }
    throw ConfigurationError.invalid(
      variable,
      'a target_session_attrs of any, read-write, read-only, primary, '
      'standby or prefer-standby',
    );
  }

  /// The name of this kind in an address, as libpq writes it.
  final String name;

  /// Whether a session whose server is [inRecovery], and whose transactions
  /// are [readOnly], is of this kind.
  ///
  /// [preferStandby] accepts only a standby here: the connection tries
  /// every host for one before it takes [any].
  bool accepts({required bool inRecovery, required bool readOnly}) =>
      switch (this) {
        any => true,
        readWrite => !readOnly,
        TargetSession.readOnly => readOnly,
        primary => !inRecovery,
        standby || preferStandby => inRecovery,
      };
}
