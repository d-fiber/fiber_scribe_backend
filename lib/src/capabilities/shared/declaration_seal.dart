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

/// The guard of a declaration whose settings are written once, in the
/// declaration, and never after it is in use.
///
/// A queue, a cron, a mail template, a cache and a storage are declared by
/// a cascade of settings on their builder, then read by the runtime. A
/// setting written twice is a mistake, and one written after the runtime
/// read the declaration would be ignored in silence; both are refused,
/// with the same wording for all of them.
///
/// ```dart
/// final seal = DeclarationSeal('queue', 'emails',
///     sealed: 'is already open', until: 'QueueCapability.open');
/// seal.check('timeout', null); // passes
/// seal.seal();
/// seal.check('timeout', null); // throws a StateError
/// ```
final class DeclarationSeal {
  /// The seal of the [kind] named [name], which says [sealed] once sealed,
  /// written before [until] when given.
  DeclarationSeal(this.kind, this.name, {required this.sealed, this.until});

  /// What is declared, such as `queue`.
  final String kind;

  /// The name of the declaration.
  final String name;

  /// Why no setting is taken any more, such as `is already open`.
  final String sealed;

  /// What reads the declaration, such as `QueueCapability.open`, or null.
  final String? until;

  /// Whether the declaration is in use, after which no setting is taken.
  bool _isSealed = false;

  /// Whether the declaration is in use.
  bool get isSealed => _isSealed;

  /// Refuses any setting from now on.
  void seal() => _isSealed = true;

  /// Refuses [setting] when it was given already, [current] not null, or
  /// when the declaration is sealed.
  ///
  /// Throws a [StateError] once sealed, and a [DuplicateDeclarationError]
  /// for a setting given twice.
  void check(String setting, Object? current) {
    if (_isSealed) {
      final before = until == null ? '' : ', before $until';
      throw StateError(
        'The $kind $name $sealed: its $setting is written in its '
        'declaration$before.',
      );
    }
    if (current != null) {
      throw DuplicateDeclarationError('$setting of the $kind', name);
    }
  }
}
