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

/// The values a passkey sends in CBOR (RFC 8949), read into Dart values.
///
/// WebAuthn writes its attestation and its public keys in CBOR. Only the
/// part WebAuthn uses is read: unsigned and negative integers, byte
/// strings, text, arrays, maps, `false`, `true` and `null`, each of a
/// definite length, as the canonical encoding of CTAP2 requires. Anything
/// else, an indefinite length, a tag, a float, more than [maxDepth] levels,
/// or a length past the end, is refused, so a crafted value cannot make
/// the reader allocate or recurse without bound.
///
/// ```dart
/// final (value, end) = Cbor.decode(bytes);
/// (value as Map)['fmt']; // none
/// ```
abstract final class Cbor {
  /// How deep arrays and maps may nest.
  static const int maxDepth = 8;

  /// The value at the start of [bytes], and the offset right after it.
  ///
  /// Throws a [FormatException] for anything outside what WebAuthn uses.
  static (Object?, int) decode(List<int> bytes, [int start = 0]) =>
      _Reader(Uint8List.fromList(bytes), start).value(0);
}

/// A reader that walks a CBOR value from an offset.
final class _Reader {
  /// A reader of [_bytes] from [_offset].
  _Reader(this._bytes, this._offset);

  /// The bytes read.
  final Uint8List _bytes;

  /// Where the next byte is read.
  int _offset;

  /// The value at the offset, at nesting [depth], and the offset after it.
  (Object?, int) value(int depth) {
    if (depth > Cbor.maxDepth) throw const FormatException('CBOR too deep');
    final head = _byte();
    final major = head >> 5;
    final minor = head & 0x1f;
    if (major == 7) {
      final simple = switch (minor) {
        20 => false,
        21 => true,
        22 => null,
        _ => throw const FormatException('CBOR simple value not read'),
      };
      return (simple, _offset);
    }
    final argument = _argument(minor);
    if (major >= 2 && argument > _bytes.length - _offset) {
      throw const FormatException('CBOR length past the end');
    }
    return switch (major) {
      0 => (argument, _offset),
      1 => (-1 - argument, _offset),
      2 => (_take(argument), _offset),
      3 => (utf8.decode(_take(argument)), _offset),
      4 => (
        [for (var index = 0; index < argument; index++) value(depth + 1).$1],
        _offset,
      ),
      5 => (_map(argument, depth), _offset),
      _ => throw const FormatException('CBOR tag not read'),
    };
  }

  /// A map of [count] entries at nesting [depth].
  Map<Object?, Object?> _map(int count, int depth) {
    final map = <Object?, Object?>{};
    for (var index = 0; index < count; index++) {
      final key = value(depth + 1).$1;
      if (map.containsKey(key)) {
        throw const FormatException('CBOR map with a key twice');
      }
      map[key] = value(depth + 1).$1;
    }
    return map;
  }

  /// The argument [minor] announces: itself under 24, or the 1, 2, 4 or 8
  /// bytes that follow.
  int _argument(int minor) {
    if (minor < 24) return minor;
    final length = switch (minor) {
      24 => 1,
      25 => 2,
      26 => 4,
      27 => 8,
      _ => throw const FormatException('CBOR length not definite'),
    };
    var argument = 0;
    for (var index = 0; index < length; index++) {
      argument = (argument << 8) | _byte();
    }
    if (argument < 0) throw const FormatException('CBOR integer too large');
    return argument;
  }

  /// The next byte.
  int _byte() {
    if (_offset >= _bytes.length) {
      throw const FormatException('CBOR ends too early');
    }
    return _bytes[_offset++];
  }

  /// The next [length] bytes.
  Uint8List _take(int length) {
    if (_offset + length > _bytes.length) {
      throw const FormatException('CBOR ends too early');
    }
    final taken = Uint8List.sublistView(_bytes, _offset, _offset + length);
    _offset += length;
    return taken;
  }
}
