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

import 'package:meta/meta.dart';

/// What travels on the broker: the job, its identifier, and its attempt.
///
/// A broker carries text, and a retry is published again as a new message.
/// The identifier and the attempt therefore travel inside the text, so a
/// handler sees the same [id] on every try and the count of tries survives a
/// republish.
///
/// It is a JSON object of three fields; anything else read from a queue is
/// not a job and goes to the dead-letter queue.
///
/// `QueueClient.push` writes one, the consumer decodes it, and a retry
/// writes it again [at] the next attempt.
///
/// ```dart
/// final envelope = Envelope.decode(
///   '{"id":"01a0","attempt":1,"data":{"accountId":"7"}}',
/// );
/// envelope.at(2).encode(); // same id and data, attempt 2
/// ```
@immutable
final class Envelope {
  /// An envelope [id] carrying [data] at [attempt].
  const Envelope({required this.id, required this.data, required this.attempt});

  /// The envelope written in [body].
  ///
  /// Throws a [FormatException] when [body] is not one.
  factory Envelope.decode(String body) {
    final json = jsonDecode(body);
    if (json case {
      'id': final String id,
      'attempt': final int attempt,
      'data': final Object? data,
    } when attempt > 0) {
      return Envelope(id: id, data: data, attempt: attempt);
    }
    throw const FormatException('not a queue envelope');
  }

  /// The identifier given at push time, kept across retries.
  final String id;

  /// The job, as the `toJson` of its model wrote it.
  final Object? data;

  /// The attempt the next delivery of this envelope is, starting at one.
  final int attempt;

  /// This envelope as the text the broker carries, with U+FFFE and U+FFFF
  /// written as JSON escapes.
  ///
  /// SQS refuses a message holding either of the two noncharacters, and
  /// `jsonEncode` writes them as they are: a job carrying one, which any
  /// text a user typed can, would be refused at every publish, and stay in
  /// the outbox or the delayed jobs for good. Escaped, the text reads back
  /// the same, on every broker. Lone surrogates need nothing, since
  /// `jsonEncode` already escapes them.
  ///
  /// ```dart
  /// Envelope(id: '01a0', data: '\uFFFF', attempt: 1).encode();
  /// // {"id":"01a0","attempt":1,"data":"￿"}
  /// ```
  String encode() => jsonEncode({
    'id': id,
    'attempt': attempt,
    'data': data,
  }).replaceAllMapped(_noncharacters, _escaped);

  /// The text every body [encode] writes for the job [id] starts with.
  ///
  /// [encode] writes the identifier first, so a body is found by its job
  /// without being read as JSON: the outbox cancels a job this way, since
  /// Postgres refuses to read as JSON a body whose data holds a NUL
  /// character.
  ///
  /// ```dart
  /// Envelope.startOf('01a0'); // {"id":"01a0",
  /// ```
  static String startOf(String id) =>
      '{"id":${jsonEncode(id).replaceAllMapped(_noncharacters, _escaped)},';

  /// The two noncharacters SQS refuses in a message, U+FFFE and U+FFFF.
  static final RegExp _noncharacters = RegExp('[\uFFFE\uFFFF]');

  /// The JSON escape of the noncharacter [match] found.
  static String _escaped(Match match) =>
      '\\u${match[0]!.codeUnitAt(0).toRadixString(16)}';

  /// This envelope at [attempt], for a retry.
  Envelope at(int attempt) => Envelope(id: id, data: data, attempt: attempt);
}
