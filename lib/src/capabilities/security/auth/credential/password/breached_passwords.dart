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

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The journal of `auth`, which names a check of a leaked password that
/// could not reach its service.
const Logger _log = Logger('auth');

/// The passwords that leaked from other services, looked up in Pwned
/// Passwords, the range API of Have I Been Pwned.
///
/// People reuse passwords, and lists of billions of leaked ones feed the
/// guessing of every sign-in form; a password from those lists falls to an
/// attacker who never saw this service. NIST SP 800-63B asks that a new
/// password be checked against them.
///
/// The password never leaves the server: only the first five characters of
/// its SHA-1 do, and the service answers every suffix it knows under that
/// prefix, hundreds of them, among which this server looks for its own
/// (k-anonymity). The answer is padded with fake suffixes (`Add-Padding`),
/// so its size says nothing either. A service that does not answer within
/// three seconds lets the password through, logged as `leaked password
/// check skipped`: the check is a policy on a new password, not a proof of
/// identity, and an outage of a third party must not stop every sign-up.
///
/// ```dart
/// final breaches = BreachedPasswords();
/// await breaches.contains('password1'); // true
/// ```
final class BreachedPasswords {
  /// The passwords leaked at [base], the API of Have I Been Pwned unless a
  /// test points elsewhere.
  BreachedPasswords({Uri? base, CloudClient? client})
    : _base = base ?? Uri.https('api.pwnedpasswords.com'),
      _client =
          client ??
          CloudClient(
            connectTimeout: const Duration(seconds: 2),
            timeout: const Duration(seconds: 3),
            maxResponseBytes: 1024 * 1024,
          );

  /// The address of the range API.
  final Uri _base;

  /// The client that asks it.
  final CloudClient _client;

  /// Whether [password] appears in a leak, false when the service cannot
  /// say.
  Future<bool> contains(String password) async {
    final digest = sha1.convert(utf8.encode(password)).toString().toUpperCase();
    final CloudResponse response;
    try {
      response = (await _client.send(
        'GET',
        _base.replace(path: '/range/${digest.substring(0, 5)}'),
        headers: {'add-padding': 'true', 'user-agent': 'scribe'},
      ))..ensureSuccess('Pwned Passwords');
    } on CloudException catch (failure) {
      _log.warning(
        'leaked password check skipped',
        fields: {'reason': failure.message},
      );
      return false;
    }
    final suffix = digest.substring(5);
    for (final line in const LineSplitter().convert(
      utf8.decode(response.bytes),
    )) {
      final colon = line.indexOf(':');
      if (colon < 0 || line.substring(0, colon) != suffix) continue;
      return (int.tryParse(line.substring(colon + 1).trim()) ?? 0) > 0;
    }
    return false;
  }

  /// Releases the connections of the client.
  void close() => _client.close();
}
