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
import 'package:scribe/src/capabilities/security/auth/credential/provider/verification/provider_key_set.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// An OpenID Connect provider as the project knows it: who issues its
/// tokens, and who the project is there.
///
/// `AuthSettings.from` reads one from `OPENID_<NAME>_ISSUER` and
/// `OPENID_<NAME>_CLIENT_IDS` for each provider a role names; a test gives
/// it with its values.
///
/// ```dart
/// const keycloak = OpenIdSettings(
///   issuer: 'https://sso.example.com/realms/staff',
///   clientIds: {'back-office'},
/// );
/// ```
@immutable
final class OpenIdSettings {
  /// The provider whose tokens [issuer] signs for [clientIds].
  const OpenIdSettings({required this.issuer, required this.clientIds});

  /// The issuer, exactly as the `iss` of its tokens writes it, trailing
  /// slash included; its discovery document is under
  /// `/.well-known/openid-configuration`.
  final String issuer;

  /// The client identifiers of the project at the provider, one of which
  /// every token must be meant for.
  final Set<String> clientIds;

  /// The provider a role names [name] in [environment], or null when its
  /// issuer is not set.
  ///
  /// The issuer is `OPENID_<NAME>_ISSUER`, an https address, or http on
  /// this machine, and the client identifiers `OPENID_<NAME>_CLIENT_IDS`,
  /// at least one. Throws a [ConfigurationError] that never quotes a value
  /// when the issuer is not such an address, or when it comes without
  /// client identifiers.
  ///
  /// ```dart
  /// OpenIdSettings.fromEnvironment(environment, 'azure-ad'); // reads OPENID_AZURE_AD_ISSUER
  /// ```
  static OpenIdSettings? fromEnvironment(Environment environment, String name) {
    final prefix = 'OPENID_${name.toUpperCase().replaceAll('-', '_')}';
    final issuer = environment.get<String?>('${prefix}_ISSUER')?.trim();
    if (issuer == null || issuer.isEmpty) return null;
    final uri = Uri.tryParse(issuer);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !ProviderKeySet.isSecureAddress(uri)) {
      throw ConfigurationError.invalid(
        '${prefix}_ISSUER',
        'the https address of the issuer, without query or fragment',
      );
    }
    final clientIds = environment
        .get<List<String>>('${prefix}_CLIENT_IDS', fallback: const [])
        .toSet();
    if (clientIds.isEmpty) {
      throw ConfigurationError.missing('${prefix}_CLIENT_IDS');
    }
    return OpenIdSettings(issuer: issuer, clientIds: clientIds);
  }
}
