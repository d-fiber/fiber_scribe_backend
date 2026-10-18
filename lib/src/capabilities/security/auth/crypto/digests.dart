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

/// The digests `auth` stores instead of a secret, and the comparison that
/// checks one.
///
/// A session, a device and a one-time token each keep only a digest of
/// their secret, so a copy of the tables opens nothing. Every check of a
/// presented secret compares digests in a time that does not depend on
/// where they first differ.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/http/auth/same_secret.dart';

/// The SHA-256 of [text], in hexadecimal.
///
/// ```dart
/// sha256Hex('abc'); // ba7816bf...
/// ```
String sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

/// The HMAC-SHA256 of [text] keyed with [key], in hexadecimal.
String hmacHex(String key, String text) =>
    Hmac(sha256, utf8.encode(key)).convert(utf8.encode(text)).toString();

/// A key of 32 bytes for [purpose], derived from [secret] with HKDF-SHA256
/// (RFC 5869), extracted under the salt `scribe-auth`.
///
/// One secret of the environment keys several things, the signature of the
/// access tokens and the chain of the refresh secrets. A key derived per
/// purpose keeps them apart: a value made with one key is never accepted
/// where the other is checked, and learning one derived key says nothing
/// about the secret or the other keys.
///
/// ```dart
/// deriveKey(sessionSecret, 'access-token v1').length; // 32
/// ```
List<int> deriveKey(String secret, String purpose) {
  final pseudoRandom = Hmac(
    sha256,
    utf8.encode('scribe-auth'),
  ).convert(utf8.encode(secret)).bytes;
  return Hmac(sha256, pseudoRandom).convert([...utf8.encode(purpose), 1]).bytes;
}

/// Whether the digest [presented] is [stored], compared in constant time.
///
/// A [stored] digest that is null or empty matches nothing, so a row read
/// without its secret column refuses every secret.
bool sameDigest(String? stored, String presented) =>
    stored != null && sameSecret(stored, presented);
