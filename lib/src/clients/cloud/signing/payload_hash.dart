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

import 'dart:isolate';

import 'package:crypto/crypto.dart';

/// The size from which [sha256Hex] hashes on another isolate, 64 KiB.
///
/// The SHA-256 of `package:crypto` reads about 130 MB a second: 64 KiB
/// hold the event loop about a millisecond, the time an answer of the
/// server may wait behind it without anyone noticing, while ten MiB hold
/// it 80 ms, during which no request of the process moves. `Isolate.run`
/// costs about a tenth of a millisecond more than hashing in place, so
/// below this size it is not worth its copy.
const int offLoopHashBytes = 64 * 1024;

/// The SHA-256 of [bytes], in lower-case hexadecimal, computed on another
/// isolate when [bytes] hold [offLoopHashBytes] or more.
///
/// The S3 signature covers the hash of the body it sends, and a stored file
/// is indexed with the hash of its bytes: both are large for a file, and
/// computed in place they would stall every other request of the process
/// for as long. The result is the same either way.
///
/// ```dart
/// await sha256Hex(utf8.encode('abc'));
/// // 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
/// ```
Future<String> sha256Hex(List<int> bytes) async =>
    bytes.length < offLoopHashBytes
    ? _sha256Hex(bytes)
    : Isolate.run(() => _sha256Hex(bytes));

/// The SHA-256 of [bytes], in lower-case hexadecimal, computed in place.
String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();
