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

import 'package:engine/services.dart' as engine;
import 'package:scribe/src/types/errors/programming_error.dart';

export 'package:engine/services.dart' show ValkeyNode, ValkeyTopology;

/// The address of Valkey, read from `VALKEY_URL`, whose refusal names the
/// variable as every address of scribe does.
///
/// ```text
/// valkey://:password@host:6379/0?pool=4&timeout_ms=2000
/// valkeys://user:password@host:6380
/// valkey+sentinel://:password@s1:26379,s2:26379,s3:26379/0?master=main
/// valkeys+cluster://user:password@node1:6379,node2:6379
/// ```
///
/// The address is read by the client in Rust of `package:engine`
/// (`engine.ValkeyUrl`), the one that connects, so that the address is read
/// the way it is used: the schemes, the `+sentinel` and `+cluster` forms, the
/// parameters (`pool`, `timeout_ms`, `connect_timeout_ms`, `master`,
/// `sentinel_user`, `sentinel_password`, `prefix`), the database in the
/// path, and the rule that a password over `valkey://` goes only to a host
/// inside the network of the server. This type only turns a refusal into a
/// [ConfigurationError]; everything else is the address of the engine, and
/// the addresses it derives ([at], [dedicated], [sentinelAt]) are too.
///
/// Two projects, or the staging and the production of one, that share a
/// Valkey database each give their own `prefix`, so that neither reads,
/// clears nor locks a key of the other; the client itself does not read
/// it, and the capabilities built on Valkey take it from [prefix].
///
/// ```dart
/// final url = ValkeyUrl.parse('valkey://:secret@127.0.0.1:56379/5?pool=2');
/// url.database; // 5
/// url.pool; // 2
/// final client = ValkeyClient(url);
/// ```
extension type ValkeyUrl._(engine.ValkeyUrl _address)
    implements engine.ValkeyUrl {
  /// The address in [raw], read for the variable [variable], trusting only
  /// [certificateAuthority] when given.
  ///
  /// [sharedBy] is the number of isolates of the process that each open a
  /// client on this address, as a production server of several isolates
  /// does: the `pool` is divided among them, rounded up and at least one
  /// each, so the process holds about `pool` connections whatever its
  /// number of isolates.
  ///
  /// ```dart
  /// ValkeyUrl.parse('valkey://valkey:6379?pool=8', sharedBy: 4).pool; // 2
  /// ValkeyUrl.parse('valkey://valkey:6379', sharedBy: 16).pool; // 1
  /// ```
  ///
  /// Throws a [ConfigurationError] naming [variable] when it is not a usable
  /// Valkey address or sends a password in clear text to a host outside the
  /// network, and naming `VALKEY_CA_CERT` when [certificateAuthority] is not
  /// a PEM certificate or comes without `valkeys`. The message never quotes
  /// the address, which holds a password.
  factory ValkeyUrl.parse(
    String raw, {
    String variable = 'VALKEY_URL',
    String? certificateAuthority,
    int sharedBy = 1,
  }) {
    try {
      return ValkeyUrl._(
        engine.ValkeyUrl.parse(
          raw,
          variable: variable,
          certificateAuthority: certificateAuthority,
          sharedBy: sharedBy,
        ),
      );
    } on engine.ValkeyUrlRefused catch (refusal) {
      throw refusal.scheme
          ? ConfigurationError.unsupportedScheme(
              refusal.variable,
              refusal.expected,
            )
          : ConfigurationError.invalid(refusal.variable, refusal.expected);
    }
  }

  /// Whether [scheme] is one of an address of Valkey, `valkey`, `redis`,
  /// their TLS forms and each of them followed by `+sentinel` or
  /// `+cluster`, so that an address read for several brokers, such as
  /// `QUEUE_URL`, hands every one of them to [ValkeyUrl.parse].
  ///
  /// ```dart
  /// ValkeyUrl.speaks('valkeys+cluster'); // true
  /// ValkeyUrl.speaks('sqs'); // false
  /// ```
  static bool speaks(String scheme) => engine.ValkeyUrl.speaks(scheme);
}
