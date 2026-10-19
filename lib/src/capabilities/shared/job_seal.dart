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

import 'package:engine/kit.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The keys that seal the jobs of the mail and of the SMS before they leave
/// the process, derived from those of `DATABASE_ENCRYPTION_KEYS`.
///
/// An email or an SMS often carries a secret: a sign-in code, the link
/// that resets a password. Pushed as it is, the secret would wait in
/// Valkey, SQS or Pub/Sub, stay in a dead-letter queue for days, and sit
/// in `__queue_outbox__`, so in every dump of the database, readable by
/// anyone who reads one of them. Sealed, a job is AES-256-GCM ciphertext
/// there, and only an instance that holds the keys reads it back.
///
/// The keys are those that already encrypt the columns declared
/// `encrypted`, so a project adds no variable and copies no new secret when
/// it moves: they never reach the database nor the broker, and every
/// instance holds them. Each key of the variable gives a key of its own,
/// derived with HKDF-SHA256 under a label of the jobs, so a job and a
/// column never share a key; the kit of `scribe/core` derives them and
/// seals, so a TypeScript instance reads the same jobs. The first key seals and every key opens, and
/// each sealed job names its key: a rotation puts the new key first and
/// keeps the old one until the queues and their dead letters hold nothing
/// it sealed.
///
/// `SmtpCapability.open` and `SmsCapability.open` build theirs with
/// [JobSeal.fromEnvironment], which refuses to start without the variable;
/// their `openWith`, which tests call, takes a [JobSeal.ephemeral] unless
/// given one. `Email` and `SmsMessage` write their JSON through
/// [sealJson] and read it back through [openJson], so the queue only ever
/// carries `{"sealed": "<key>.<ciphertext>"}`, and a job that does not
/// open is refused by their `fromJson`. One altered, sealed for another
/// queue or not sealed at all throws a [FormatException], and the queue
/// buries it at once in its dead letters as unreadable; one sealed under a
/// key this seal does not hold throws an [UnknownSealKey], and the queue
/// tries it again later, since an instance started before a new key was
/// added does not hold it yet.
///
/// ```dart
/// final seal = JobSeal.parse('k1:${base64.encode(key)}');
/// final sealed = seal.seal('{"to":"+33612345678"}', 'sms');
/// seal.open(sealed, 'sms'); // '{"to":"+33612345678"}'
/// seal.open(sealed, 'mail'); // throws a FormatException
/// ```
final class JobSeal {
  /// A seal on [_cipher].
  JobSeal._(this._cipher);

  /// The seal of the keys of `DATABASE_ENCRYPTION_KEYS`, read from the
  /// open `Environment`.
  ///
  /// Throws a [ConfigurationError] when the variable is not set, since a
  /// job sent in clear would leave every code and every link it carries in
  /// the broker, and what [JobSeal.parse] throws for a malformed one.
  factory JobSeal.fromEnvironment() => JobSeal.parse(
    Environment.lookup<String>(variable) ??
        (throw ConfigurationError.missing(variable)),
  );

  /// The seal of the keys of [spec], `id:base64,id:base64`, written as
  /// `DATABASE_ENCRYPTION_KEYS` writes them: the first seals, every one
  /// opens.
  ///
  /// Throws a [ConfigurationError] naming the variable for a malformed
  /// entry, an identifier given twice, or a key that is not 32 bytes.
  factory JobSeal.parse(String spec) {
    try {
      return JobSeal._(JobCipher.parse(spec));
    } on KitFailure catch (failure) {
      throw ConfigurationError.invalid(variable, failure.message);
    }
  }

  /// A seal on a random key that only this process holds.
  ///
  /// A job it seals opens on no other instance, so it serves a test or a
  /// server of one process, never a deployment of several instances.
  factory JobSeal.ephemeral() => JobSeal._(JobCipher.ephemeral());

  /// The variable the keys are read from.
  static const String variable = 'DATABASE_ENCRYPTION_KEYS';

  /// The derived keys, kept by the kit of `scribe/core`, which seals and
  /// opens as it does for a TypeScript project.
  final JobCipher _cipher;

  /// [plain] sealed for [purpose], the name of the queue it waits in:
  /// `<key>.<nonce, ciphertext and tag in base64url>`.
  ///
  /// [purpose] is the associated data, so a job copied from the queue of
  /// the SMS into that of the mail does not open.
  String seal(String plain, String purpose) => _cipher.seal(plain, purpose);

  /// The text [sealed] holds for [purpose].
  ///
  /// Throws an [UnknownSealKey] when [sealed] names a key this seal does
  /// not hold, and a [FormatException], which names neither the text nor
  /// the key, when it does not open otherwise: altered, sealed for another
  /// queue, or not sealed at all.
  String open(String sealed, String purpose) =>
      switch (_cipher.open(sealed, purpose)) {
        OpenedJob(:final text) => text,
        UnknownJobKey() => throw UnknownSealKey(purpose),
        UnreadableJob() => throw FormatException(
          'A job of $purpose does not open.',
        ),
      };

  /// [json] sealed for [purpose], as the one field `sealed` of the JSON
  /// the queue carries.
  ///
  /// ```dart
  /// seal.sealJson({'to': '+33612345678'}, 'sms'); // {'sealed': 'k1.AbC...'}
  /// ```
  Map<String, Object?> sealJson(Map<String, Object?> json, String purpose) => {
    'sealed': seal(jsonEncode(json), purpose),
  };

  /// The JSON [sealed], written by [sealJson] for [purpose], holds.
  ///
  /// Throws a [FormatException] when [sealed] has no field `sealed`, and
  /// what [open] throws when it does not open.
  Map<String, Object?> openJson(Map<String, Object?> sealed, String purpose) {
    final text = sealed['sealed'];
    if (text is! String) {
      throw FormatException('A job of $purpose is not sealed.');
    }
    final json = jsonDecode(open(text, purpose));
    if (json is! Map<String, Object?>) {
      throw FormatException('A job of $purpose is not an object.');
    }
    return json;
  }
}

/// The refusal of a job sealed under a key the seal does not hold.
///
/// A rolling deployment that adds a key to `DATABASE_ENCRYPTION_KEYS`
/// starts instances that seal under it while older instances, which do not
/// hold it yet, still consume the queues. Read as an altered job, such a
/// job would be buried at once, and the email or the SMS would never leave;
/// apart from the [FormatException] of a job that does not open, it is
/// tried again later, by which time the instance that reads it holds the
/// key.
///
/// `JobSeal.open` throws it, `Models.read` lets it through as a
/// [NotReadableYet], and `JobJudge.unopened` decides the retry.
///
/// ```dart
/// try {
///   seal.open(sealed, 'mail');
/// } on UnknownSealKey {
///   // try again once this instance holds the key
/// }
/// ```
final class UnknownSealKey implements NotReadableYet {
  /// The refusal of a job of [purpose] sealed under a key not held.
  const UnknownSealKey(this.purpose);

  /// The name of the queue the job waits in, `mail` or `sms`.
  final String purpose;

  @override
  String toString() =>
      'UnknownSealKey: a job of $purpose is sealed under a key this '
      'instance does not hold.';
}
