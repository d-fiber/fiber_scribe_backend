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

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:hashlib/hashlib.dart' as hashlib;
import 'package:scribe/src/types/errors/refusal.dart';

/// Hashes and checks passwords with Argon2id, away from the event loop.
///
/// The parameters are the minimum OWASP gives for Argon2id, 19 MiB of
/// memory, two passes and one lane: about 45 ms per hash in compiled Dart
/// on the machine they were measured on (`hashlib` 2.4.2, which matches the
/// test vector of RFC 9106). Each hash runs in a short-lived isolate, so
/// that the requests sharing the event loop do not wait for it, and at most
/// [concurrency] run at once, which bounds the memory a burst of sign-ins
/// can take. At most [maxWaiting] more wait for a turn: beyond them, a hash
/// or a check throws a [Refusal.unavailable], which a route answers 503
/// with a `Retry-After` of [busyRetryAfter]. A queue without a bound would
/// let a flood of sign-ins hold every request it ever accepted, each with
/// its password in memory, and answer all of them too late to matter.
///
/// The stored text is the PHC string,
/// `$argon2id$v=19$m=...,t=...,p=...$salt$hash`, which carries its own
/// parameters: raising them later rehashes each password at its next sign-in
/// ([needsRehash]) without breaking the others.
///
/// `AuthCapability.open` builds one with the parameters of OWASP unless the project,
/// or a test that wants fast hashes, passes its own.
///
/// ```dart
/// final hasher = PasswordHasher();
/// final stored = await hasher.hash('a long password');
/// await hasher.verify('a long password', stored); // true
/// ```
final class PasswordHasher {
  /// A hasher with the given parameters, those of OWASP by default.
  PasswordHasher({
    this.memoryKib = 19456,
    this.iterations = 2,
    this.concurrency = 4,
    this.maxWaiting = 64,
  });

  /// The memory each hash takes, in kibibytes.
  final int memoryKib;

  /// The number of passes over that memory.
  final int iterations;

  /// The most hashes running at once in this process.
  final int concurrency;

  /// The most hashes waiting for a turn, beyond which a new one is refused:
  /// 64 by default, about a second of waiting with four hashes of 45 ms at
  /// once.
  final int maxWaiting;

  /// How long a caller refused for a full queue waits before trying again,
  /// one second.
  static const Duration busyRetryAfter = Duration(seconds: 1);

  /// The source of the salts, drawn from the system.
  static final Random _random = Random.secure();

  /// How many hashes run now, [concurrency] at most.
  int _running = 0;

  /// The hashes waiting for a turn, first come first served.
  final List<Completer<void>> _waiting = [];

  /// The hash of a random password that [verifyNothing] checks against,
  /// made at its first call.
  String? _decoy;

  /// The PHC string of [password], with a random salt of 16 bytes.
  Future<String> hash(String password) {
    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    final memory = memoryKib;
    final passes = iterations;
    return _bounded(
      () => Isolate.run(
        () => hashlib.Argon2(
          parallelism: 1,
          memorySizeKB: memory,
          iterations: passes,
          hashLength: 32,
          salt: salt,
        ).encode(utf8.encode(password)),
      ),
    );
  }

  /// Whether [password] is the one [encoded] was made from.
  ///
  /// The derived bytes are compared in constant time. A malformed [encoded]
  /// answers false.
  Future<bool> verify(String password, String encoded) {
    final match = _phc.firstMatch(encoded);
    if (match == null) return Future.value(false);
    final memory = int.parse(match[1]!);
    final passes = int.parse(match[2]!);
    final List<int> salt;
    final List<int> expected;
    try {
      salt = _decode(match[3]!);
      expected = _decode(match[4]!);
    } on FormatException {
      return Future.value(false);
    }
    return _bounded(
      () => Isolate.run(() {
        final derived = hashlib.Argon2(
          parallelism: 1,
          memorySizeKB: memory,
          iterations: passes,
          hashLength: expected.length,
          salt: salt,
        ).convert(utf8.encode(password)).bytes;
        return _sameBytes(derived, expected);
      }),
    );
  }

  /// Spends the time of one verification against nothing, so that a
  /// sign-in for an unknown address takes as long as one with a wrong
  /// password.
  Future<void> verifyNothing(String password) async {
    final decoy = _decoy ??= await hash('decoy ${_random.nextInt(1 << 30)}');
    await verify(password, decoy);
  }

  /// Whether [encoded] was made with parameters other than this hasher's.
  bool needsRehash(String encoded) {
    final match = _phc.firstMatch(encoded);
    return match == null ||
        int.parse(match[1]!) != memoryKib ||
        int.parse(match[2]!) != iterations;
  }

  /// The PHC string of an Argon2id hash with one lane: memory, passes,
  /// salt and hash, the last two in base64 without padding.
  static final RegExp _phc = RegExp(
    r'^\$argon2id\$v=19\$m=(\d{1,7}),t=(\d{1,2}),p=1\$([A-Za-z0-9+/]{11,64})\$([A-Za-z0-9+/]{22,86})$',
  );

  /// The bytes of [text], base64 without padding as PHC strings write it.
  static List<int> _decode(String text) =>
      base64.decode(text.padRight((text.length + 3) & ~3, '='));

  /// The result of [work], started once fewer than [concurrency] hashes
  /// run.
  ///
  /// Throws a [Refusal.unavailable] when [maxWaiting] hashes already wait.
  Future<T> _bounded<T>(Future<T> Function() work) async {
    if (_running >= concurrency) {
      if (_waiting.length >= maxWaiting) {
        throw const Refusal.unavailable(
          'Too many passwords are being checked. Try again in a moment.',
          retryAfter: busyRetryAfter,
        );
      }
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await work();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete();
      } else {
        _running--;
      }
    }
  }

  /// Whether [a] and [b] hold the same bytes, compared in a time that does
  /// not depend on where they first differ.
  static bool _sameBytes(List<int> a, List<int> b) {
    var difference = a.length ^ b.length;
    for (var index = 0; index < a.length && index < b.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }
}
