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
import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// Reads the replies of a Valkey server, in the RESP2 protocol, from the
/// chunks of bytes a socket delivers.
///
/// Bytes arrive in arbitrary pieces, so a reply may be split across chunks.
/// [add] keeps what it is given, and [next] answers a complete reply or
/// reports that more bytes are needed. The parse resumes where it stopped:
/// the arrays still open and the items read into them are kept across
/// calls, and only an element cut in the middle is read again, so a reply
/// of N items arriving in C chunks costs N, not N times C. Restarting from
/// the start of the reply made a 100 000-item array in 16 KiB chunks take
/// over half a second of the event loop.
///
/// A simple string becomes a [String], an integer an [int], a bulk string a
/// [String] decoded from UTF-8, a null bulk or array `null`, an array a
/// [List], and an error a [ValkeyCommandFailure] value, which the connection
/// throws to the command that caused it.
///
/// A bulk string that is not UTF-8 is still a well-framed value, written
/// by another client or by a bug: its bad bytes read as U+FFFD, the
/// replacement character, and the reply goes on. Throwing instead would
/// drop the connection and fail the command again on every read, so one
/// such entry in the stream of a queue would stop the queue for good; read
/// with replacement, its body no longer decodes as a job, and the worker
/// buries it as unreadable. Every value this package writes is UTF-8, so
/// only a value written from outside it can lose bytes this way.
///
/// The bytes come from a peer this process does not control: a Valkey
/// behind a broken proxy, or anything that answers on its address. Every
/// length is read strictly, as decimal digits that fit in 64 bits, and
/// every reply is bounded: a reply past [maxReplyBytes], a line past
/// [maxLineBytes] or arrays nested past [maxDepth] are refused before they
/// are buffered, so a peer can neither exhaust the memory of the process
/// nor throw anything but a [ValkeyUnavailable] out of [next].
///
/// Bytes that are not RESP2 make [next] throw a [ValkeyUnavailable]: the
/// stream can no longer be cut into replies, so the connection that reads
/// it has to be dropped.
///
/// ```dart
/// final reader = RespReader()..add(utf8.encode('*2\r\n:1\r\n\$2\r\nhi\r\n'));
/// reader.next(); // [1, 'hi']
/// reader.next(); // RespReader.incomplete
/// ```
final class RespReader {
  /// A reader that refuses any reply larger than [maxReplyBytes].
  RespReader({this.maxReplyBytes = defaultMaxReplyBytes});

  /// The largest reply read by default, 512 MiB, the largest value Valkey
  /// itself stores (`proto-max-bulk-len`), so no reply of a sound server
  /// is refused.
  static const int defaultMaxReplyBytes = 512 * 1024 * 1024;

  /// The longest simple string or error line, 64 KiB; Valkey's own lines
  /// are a few words, and its longest error quotes a script error.
  static const int maxLineBytes = 64 * 1024;

  /// How deep arrays may nest, 32; the deepest reply a command of this
  /// package reads, `XREADGROUP`, nests four.
  static const int maxDepth = 32;

  /// The size of the buffer of a new reader, 4 KiB, which holds the reply
  /// of most commands at once.
  static const int initialCapacity = 4096;

  /// The largest buffer kept once every byte in it is read, 64 KiB: a
  /// buffer grown past it for one large reply goes back to
  /// [initialCapacity], so a single value of 100 MB does not hold 128 MiB
  /// for the life of the connection.
  static const int keptCapacity = 64 * 1024;

  /// What [next] answers when the buffer holds no complete reply.
  static const Object incomplete = _Incomplete();

  /// The marker [_readOne] answers when it opened a non-empty array, whose
  /// items come next.
  static const Object _opened = _Opened();

  /// The smallest 64-bit integer, which the digits of a number are summed
  /// towards so that it can be read without overflowing.
  static const int _minInt = -9223372036854775808;

  /// The decoder of bulk strings, which reads a byte sequence that is not
  /// UTF-8 as U+FFFD instead of throwing.
  static const Utf8Decoder _utf8 = Utf8Decoder(allowMalformed: true);

  /// The carriage return that starts the end of every line.
  static const int _cr = 0x0d;

  /// The line feed that ends every line.
  static const int _lf = 0x0a;

  /// The largest reply, in bytes, this reader accepts.
  final int maxReplyBytes;

  /// The bytes received and not yet dropped, read from [_offset] to
  /// [_length].
  Uint8List _buffer = Uint8List(initialCapacity);

  /// The size of the buffer, for the tests that check it shrinks once a
  /// large reply is read.
  @visibleForTesting
  int get capacity => _buffer.length;

  /// How many bytes of [_buffer] hold received data.
  int _length = 0;

  /// Where the next unread byte of [_buffer] is.
  int _offset = 0;

  /// How many bytes of the line being read are already known to hold no
  /// CRLF, so that a line arriving one byte at a time is scanned once.
  int _searched = 0;

  /// How many bytes the elements of the current reply already read take.
  int _replyBytes = 0;

  /// The arrays of the current reply that are still being read, the
  /// outermost first.
  final List<_OpenArray> _open = [];

  /// Whether no byte of a reply waits in this reader, so that a byte that
  /// arrives next starts a new reply.
  bool get isEmpty => _offset == _length && _open.isEmpty;

  /// Keeps [chunk] for the next replies.
  ///
  /// Read bytes are dropped by moving the unread ones to the front, and the
  /// buffer doubles when it is too small, so a large reply arriving in many
  /// chunks costs a linear amount of copying, not a quadratic one.
  void add(List<int> chunk) {
    final unread = _length - _offset;
    if (_offset > 0) {
      _buffer.setRange(0, unread, _buffer, _offset);
      _length = unread;
      _offset = 0;
    }
    final needed = _length + chunk.length;
    if (needed > _buffer.length) {
      var capacity = _buffer.length * 2;
      while (capacity < needed) {
        capacity *= 2;
      }
      _buffer = Uint8List(capacity)..setRange(0, _length, _buffer);
    }
    _buffer.setRange(_length, needed, chunk);
    _length = needed;
  }

  /// The next complete reply, or [incomplete] when more bytes are needed.
  ///
  /// Once a reply leaves no unread byte behind, a buffer grown past
  /// [keptCapacity] is dropped for one of [initialCapacity].
  ///
  /// Throws a [ValkeyUnavailable] when the bytes are not a RESP2 reply this
  /// reader can decode, or when the reply outgrows [maxReplyBytes]; what
  /// follows them cannot be trusted either.
  Object? next() {
    while (true) {
      final start = _offset;
      final element = _readOne();
      if (identical(element, incomplete)) {
        _offset = start;
        _checkSize(_length - start);
        return incomplete;
      }
      _replyBytes += _offset - start;
      _checkSize(0);
      if (identical(element, _opened)) continue;
      var value = element;
      while (true) {
        if (_open.isEmpty) {
          _replyBytes = 0;
          _shrinkWhenRead();
          return value;
        }
        final array = _open.last..items.add(value);
        if (array.items.length < array.count) break;
        _open.removeLast();
        value = array.items;
      }
    }
  }

  /// Drops a buffer grown past [keptCapacity] for one of
  /// [initialCapacity], once every byte in it is read.
  void _shrinkWhenRead() {
    if (_offset < _length || _buffer.length <= keptCapacity) return;
    _buffer = Uint8List(initialCapacity);
    _offset = 0;
    _length = 0;
    _searched = 0;
  }

  /// Checks that the current reply, with [pending] bytes still to read,
  /// stays within [maxReplyBytes].
  ///
  /// Throws a [ValkeyUnavailable] when it does not.
  void _checkSize(int pending) {
    if (pending > maxReplyBytes - _replyBytes) {
      throw const ValkeyUnavailable('Valkey sent a reply larger than allowed');
    }
  }

  /// The element that starts at [_offset], leaving [_offset] after what it
  /// read: a value, [_opened] for the start of a non-empty array, which it
  /// pushes on [_open], or [incomplete] when the element is cut.
  ///
  /// Throws a [ValkeyUnavailable] on a type byte it does not know, a length
  /// or integer that is not a number, a length that no reply may have, a
  /// bulk string not followed by CRLF, and arrays nested deeper than
  /// [maxDepth].
  Object? _readOne() {
    if (_offset >= _length) return incomplete;
    final type =
        RespType.of(_buffer[_offset++]) ??
        (throw const ValkeyUnavailable(
          'Valkey sent a reply this client cannot read',
        ));
    switch (type) {
      case RespType.simpleString:
        return _line() ?? incomplete;
      case RespType.error:
        final line = _line();
        return line == null ? incomplete : ValkeyCommandFailure(line);
      case RespType.integer:
        return _number() ?? incomplete;
      case RespType.bulkString:
        final length = _size();
        if (length == null) return incomplete;
        if (length == -1) return null;
        if (length > maxReplyBytes - _replyBytes) {
          throw const ValkeyUnavailable(
            'Valkey sent a value larger than allowed',
          );
        }
        if (_length - _offset - 2 < length) return incomplete;
        final end = _offset + length;
        if (_buffer[end] != _cr || _buffer[end + 1] != _lf) {
          throw const ValkeyUnavailable(
            'Valkey sent a value longer than its length',
          );
        }
        final text = _utf8.convert(_buffer, _offset, end);
        _offset = end + 2;
        return text;
      case RespType.array:
        final count = _size();
        if (count == null) return incomplete;
        if (count == -1) return null;
        if (count == 0) return <Object?>[];
        if (_open.length >= maxDepth) {
          throw const ValkeyUnavailable(
            'Valkey sent arrays nested deeper than allowed',
          );
        }
        _open.add(_OpenArray(count));
        return _opened;
    }
  }

  /// The length of a bulk string or the count of an array, from 0 up, or
  /// -1 for null, read as [_number] reads it; null when its line is cut.
  ///
  /// Throws a [ValkeyUnavailable] on any other negative value, which RESP2
  /// does not define.
  int? _size() {
    final length = _number();
    if (length != null && length < -1) {
      throw const ValkeyUnavailable('Valkey sent a negative length');
    }
    return length;
  }

  /// The integer on the line that starts at [_offset], leaving [_offset]
  /// past its CRLF, or null when the line is cut.
  ///
  /// The digits are read from the bytes themselves, with no string in
  /// between: an optional `-`, then one to nineteen decimal digits whose
  /// value fits in 64 bits, then CRLF. Throws a [ValkeyUnavailable] on
  /// anything else, such as a sign `+`, a space, `0x` or a carriage return
  /// without its line feed.
  int? _number() {
    var index = _offset;
    final negative = index < _length && _buffer[index] == 0x2d;
    if (negative) index++;
    final digits = index;
    var value = 0;
    while (true) {
      if (index >= _length) return null;
      final byte = _buffer[index];
      if (byte == _cr) break;
      final digit = byte - 0x30;
      if (digit < 0 || digit > 9 || value < (_minInt + digit) ~/ 10) {
        throw const ValkeyUnavailable(
          'Valkey sent a length or an integer that is not a number',
        );
      }
      value = value * 10 - digit;
      index++;
    }
    if (index == digits || (!negative && value == _minInt)) {
      throw const ValkeyUnavailable(
        'Valkey sent a length or an integer that is not a number',
      );
    }
    if (index + 1 >= _length) return null;
    if (_buffer[index + 1] != _lf) {
      throw const ValkeyUnavailable('Valkey sent a line without its CRLF');
    }
    _offset = index + 2;
    return negative ? value : -value;
  }

  /// The line that starts at [_offset], without its CRLF, or `null` when the
  /// CRLF has not arrived; [_offset] moves past the CRLF only when it has.
  ///
  /// The search resumes after the bytes [_searched] already covered, so a
  /// line that arrives in many chunks is scanned once. Throws a
  /// [ValkeyUnavailable] once the line is longer than [maxLineBytes].
  String? _line() {
    final last = _length - 1;
    for (var index = _offset + _searched; index < last; index++) {
      if (_buffer[index] == _cr && _buffer[index + 1] == _lf) {
        if (index - _offset > maxLineBytes) break;
        final line = latin1.decode(
          Uint8List.sublistView(_buffer, _offset, index),
        );
        _offset = index + 2;
        _searched = 0;
        return line;
      }
    }
    if (_length - _offset > maxLineBytes + 1) {
      _searched = 0;
      throw const ValkeyUnavailable('Valkey sent a line longer than allowed');
    }
    _searched = max(0, last - _offset);
    return null;
  }
}

/// The kinds of reply RESP2 sends, each announced by its first byte.
///
/// ```dart
/// RespType.of(0x2a); // RespType.array
/// RespType.of(0x25); // null: a RESP3 map, which this client never asks for
/// ```
enum RespType {
  /// `+OK`, a line of text.
  simpleString(0x2b),

  /// `-ERR ...`, the refusal of a command.
  error(0x2d),

  /// `:42`, a whole number.
  integer(0x3a),

  /// `$5` then five bytes, a text that may hold any byte, or null at `$-1`.
  bulkString(0x24),

  /// `*2` then two replies, or null at `*-1`.
  array(0x2a);

  /// The kind announced by [byte].
  const RespType(this.byte);

  /// The first byte of a reply of this kind.
  final int byte;

  /// The kind [byte] announces, or null for a byte RESP2 does not use.
  static RespType? of(int byte) => switch (byte) {
    0x2b => simpleString,
    0x2d => error,
    0x3a => integer,
    0x24 => bulkString,
    0x2a => array,
    _ => null,
  };
}

/// The type of [RespReader.incomplete], a marker that no reply can equal.
final class _Incomplete {
  /// The single marker.
  const _Incomplete();
}

/// The type of the marker of an array just opened, a class of its own so
/// that it is never identical to [_Incomplete], as two equal constants
/// would be.
final class _Opened {
  /// The single marker.
  const _Opened();
}

/// An array of a reply whose items are still arriving.
final class _OpenArray {
  /// The array of [count] items, none read yet.
  _OpenArray(this.count);

  /// How many items the array holds.
  final int count;

  /// The items read so far, in order.
  final items = <Object?>[];
}
