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
import 'dart:isolate';
import 'dart:math';

import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/types/errors/refusal.dart';

/// Hashes and checks passwords with Argon2id, away from the event loop.
///
/// The parameters are the minimum OWASP gives for Argon2id, 19 MiB of
/// memory, two passes and one lane. The kit of `scribe/core` hashes, in
/// Rust, so a TypeScript project checks the same stored passwords. Each
/// hash runs in a short-lived isolate, so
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
  /// 64 by default, about half a second of waiting with four hashes of 30 ms at
  /// once.
  final int maxWaiting;

  /// How long a caller refused for a full queue waits before trying again,
  /// one second.
  static const Duration busyRetryAfter = Duration(seconds: 1);

  /// The source of the decoy password of [verifyNothing].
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
    final memory = memoryKib;
    final passes = iterations;
    return _bounded(
      () => Isolate.run(
        () => kit.hashPassword(
          password,
          memoryKib: memory,
          iterations: passes,
        ),
      ),
    );
  }

  /// Whether [password] is the one [encoded] was made from.
  ///
  /// The derived bytes are compared in constant time. A malformed [encoded]
  /// answers false.
  Future<bool> verify(String password, String encoded) {
    return _bounded(
      () => Isolate.run(() => kit.verifyPassword(password, encoded)),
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
  bool needsRehash(String encoded) => kit.passwordNeedsRehash(
    encoded,
    memoryKib: memoryKib,
    iterations: iterations,
  );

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
}
