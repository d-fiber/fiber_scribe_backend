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
import 'dart:typed_data';

/// Encodes a command in the RESP2 protocol: an array of bulk strings.
///
/// Every argument travels as a length-prefixed string, so no value, whatever
/// it holds, can be read by Valkey as part of the command: a key or a value
/// that holds `\r\n*1\r\n` stays one argument.
///
/// ```dart
/// RespWriter.encode(['GET', 'key']); // *2\r\n$3\r\nGET\r\n$3\r\nkey\r\n
/// ```
abstract final class RespWriter {
  /// The bytes of the command made of [arguments], each a [String], an
  /// [int] or bytes.
  ///
  /// The command is measured first, then written into one buffer of its
  /// exact size: an ASCII text is copied as it is and only another text is
  /// encoded to UTF-8 first, so a command of short keys costs one
  /// allocation instead of one per argument and per length.
  ///
  /// Throws an [ArgumentError] for an argument of another type.
  static Uint8List encode(List<Object> arguments) {
    final parts = <Object>[];
    var size = _arrayHeader(arguments.length);
    for (final argument in arguments) {
      final part = switch (argument) {
        final String text => _isAscii(text) ? text : utf8.encode(text),
        final int number => '$number',
        final List<int> raw => raw,
        _ => throw ArgumentError.value(
          argument.runtimeType,
          'arguments',
          'must be String, int or bytes',
        ),
      };
      parts.add(part);
      size += _bulkSize(_lengthOf(part));
    }
    final out = Uint8List(size);
    var at = _writeHeader(out, 0, 0x2a, arguments.length);
    for (final part in parts) {
      at = _writeHeader(out, at, 0x24, _lengthOf(part));
      if (part is String) {
        for (var index = 0; index < part.length; index++) {
          out[at++] = part.codeUnitAt(index);
        }
      } else {
        final bytes = part as List<int>;
        out.setRange(at, at + bytes.length, bytes);
        at += bytes.length;
      }
      out[at++] = 0x0d;
      out[at++] = 0x0a;
    }
    return out;
  }

  /// The length in bytes of [part], an ASCII text or bytes.
  static int _lengthOf(Object part) =>
      part is String ? part.length : (part as List<int>).length;

  /// Whether every code unit of [text] is ASCII, so that its UTF-8 bytes
  /// are its code units.
  static bool _isAscii(String text) {
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) > 0x7f) return false;
    }
    return true;
  }

  /// The bytes of the header of an array of [count] items, `*<count>\r\n`.
  static int _arrayHeader(int count) => 1 + _digits(count) + 2;

  /// The bytes of a bulk string of [length] bytes, its header, its bytes
  /// and its CRLF.
  static int _bulkSize(int length) => 1 + _digits(length) + 2 + length + 2;

  /// How many decimal digits [value], zero or more, takes.
  static int _digits(int value) {
    var digits = 1;
    for (var rest = value; rest >= 10; rest ~/= 10) {
      digits++;
    }
    return digits;
  }

  /// Writes [type], the decimal digits of [value] and CRLF into [out] at
  /// [at], and answers where the next byte goes.
  static int _writeHeader(Uint8List out, int at, int type, int value) {
    out[at] = type;
    final end = at + 1 + _digits(value);
    var rest = value;
    for (var index = end - 1; index > at; index--) {
      out[index] = 0x30 + rest % 10;
      rest ~/= 10;
    }
    out[end] = 0x0d;
    out[end + 1] = 0x0a;
    return end + 2;
  }
}
