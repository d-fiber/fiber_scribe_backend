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

import 'package:scribe/src/process/logging/logger.dart';

/// Collects the lines a [Logger] writes, for a test to read back.
///
/// A test that checks what was logged, or that a secret was not, needs the
/// lines themselves rather than the standard output. The recorder is the sink
/// of the logger, and [entries] decodes the lines written as JSON.
///
/// ```dart
/// final log = LogRecorder();
/// Logger.configure(sink: log.call, format: LogFormat.json);
/// expect(log.entries.single['message'], 'session issued');
/// ```
final class LogRecorder {
  /// The lines received, in order.
  final List<String> _lines = [];

  /// The lines written so far, in order.
  List<String> get lines => List.unmodifiable(_lines);

  /// The lines written so far, decoded from JSON.
  ///
  /// Only meaningful when the logger writes [LogFormat.json].
  List<Map<String, Object?>> get entries => [
    for (final line in _lines) jsonDecode(line) as Map<String, Object?>,
  ];

  /// Records [line]; pass this method as the logger's sink.
  void call(String line) => _lines.add(line);

  /// Forgets every line.
  void clear() => _lines.clear();
}
