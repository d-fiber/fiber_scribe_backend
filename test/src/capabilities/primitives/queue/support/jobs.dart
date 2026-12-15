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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/types.dart';

/// A job that carries one line of text.
final class Note extends JsonModel {
  /// A note of [text].
  const Note(this.text);

  /// The note [toJson] wrote.
  Note.fromJson(Map<String, Object?> json) : text = json['text']! as String;

  /// The line of text.
  final String text;

  @override
  Map<String, Object?> toJson() => {'text': text};
}

/// A queue of notes, run by [handle].
QueueClientBuilder<Note> textQueue(
  String name,
  Future<void> Function(QueueMessage<Note> message) handle, {
  int maxRetries = 2,
  Duration processingTimeout = const Duration(seconds: 5),
}) => QueueClientBuilder<Note>(name)
  ..handle(handle)
  ..retries(maxRetries)
  ..backoff(
    const Duration(milliseconds: 1),
    max: const Duration(milliseconds: 2),
  )
  ..timeout(processingTimeout);
