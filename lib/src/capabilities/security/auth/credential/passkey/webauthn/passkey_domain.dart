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

import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The domain and the origins of the passkeys of [environment], which
/// `AuthSettings.from` reads: its
/// `PASSKEY_RP_ID` and `PASSKEY_ORIGINS`, or the host and the origin of
/// [appUrl]; no domain when neither gives one.
///
/// Throws a [ConfigurationError] when the domain is not a host name, or
/// when an origin is served neither on it nor under it, or by http
/// outside this machine: a browser refuses a passkey of a domain the page
/// is not on, and a passkey over http proves nothing.
(String?, Set<String>) passkeyDomainOf(
  Environment environment,
  Uri? appUrl,
) {
  final rpId =
      environment.get<String?>('PASSKEY_RP_ID')?.trim().toLowerCase() ??
      (appUrl == null || appUrl.host.isEmpty ? null : appUrl.host);
  if (rpId == null) return (null, const {});
  if (!RegExp(
    r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$',
  ).hasMatch(rpId)) {
    throw ConfigurationError.invalid(
      'PASSKEY_RP_ID',
      'a host name, such as example.com',
    );
  }
  final listed = environment
      .get<List<String>>('PASSKEY_ORIGINS', fallback: const [])
      .toSet();
  final origins = listed.isNotEmpty
      ? listed
      : {if (appUrl != null && appUrl.host.isNotEmpty) appUrl.origin};
  for (final origin in origins) {
    if (origin.startsWith('android:apk-key-hash:')) continue;
    final uri = Uri.tryParse(origin);
    final host = uri?.host ?? '';
    final local = host == 'localhost' || host == '127.0.0.1';
    final secure = uri?.scheme == 'https' || (uri?.scheme == 'http' && local);
    if (!secure || !(host == rpId || host.endsWith('.$rpId'))) {
      throw ConfigurationError.invalid(
        'PASSKEY_ORIGINS',
        'https origins on PASSKEY_RP_ID or under it',
      );
    }
  }
  return (rpId, origins);
}
