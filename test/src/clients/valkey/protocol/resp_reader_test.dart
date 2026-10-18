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

import 'package:scribe/src/clients/valkey/protocol/resp_reader.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:test/test.dart';
import '../../../support/clients.dart';

const _nested =
    '*4\r\n'
    '+OK\r\n'
    '*3\r\n:42\r\n\$4\r\nhé!\r\n*-1\r\n'
    '*0\r\n'
    '-ERR wrong\r\n'
    ':7\r\n';

List<Object?> _all(RespReader reader) {
  final replies = <Object?>[];
  while (true) {
    final reply = reader.next();
    if (identical(reply, RespReader.incomplete)) return replies;
    replies.add(reply);
  }
}

String _describe(Object? value) => switch (value) {
  ValkeyCommandFailure(:final message) => 'error($message)',
  final List<Object?> items => '[${items.map(_describe).join(', ')}]',
  _ => '$value',
};

void main() {
  group('RespReader', () {
    test('shrinks its buffer once a large reply is read whole', () {
      final value = 'x' * (4 * 1024 * 1024);
      final reader = RespReader()
        ..add(utf8.encode('\$${value.length}\r\n$value\r\n'));
      expect(reader.capacity, greaterThan(RespReader.keptCapacity));

      expect(reader.next(), value);

      expect(
        reader.capacity,
        RespReader.initialCapacity,
        reason: 'the buffer of a 4 MiB reply was kept',
      );
      reader.add(utf8.encode(':7\r\n'));
      expect(reader.next(), 7);
    });

    test('keeps its buffer while bytes of the next reply wait in it', () {
      final value = 'x' * (1024 * 1024);
      final reader = RespReader()
        ..add(utf8.encode('\$${value.length}\r\n$value\r\n:7\r\n:'));

      expect(reader.next(), value);
      expect(reader.capacity, greaterThan(RespReader.keptCapacity));
      expect(reader.next(), 7);
      expect(reader.next(), same(RespReader.incomplete));
      reader.add(utf8.encode('8\r\n'));
      expect(reader.next(), 8);
      expect(reader.capacity, RespReader.initialCapacity);
    });

    test('reads the same replies however the bytes are split', () {
      final bytes = utf8.encode(_nested);
      final whole = RespReader()..add(bytes);
      final expected = _all(whole).map(_describe).toList();
      expect(expected, [
        '[OK, [42, hé!, null], [], error(ERR wrong)]',
        '7',
      ]);

      for (var size = 1; size <= bytes.length; size++) {
        final reader = RespReader();
        final replies = <Object?>[];
        for (var at = 0; at < bytes.length; at += size) {
          reader.add(bytes.sublist(at, (at + size).clamp(0, bytes.length)));
          replies.addAll(_all(reader));
        }
        expect(replies.map(_describe).toList(), expected, reason: 'size $size');
      }
    });

    test('reads a large array in chunks in linear time', () {
      const count = 100000;
      final bytes = utf8.encode(
        '*$count\r\n${[for (var i = 0; i < count; i++) '\$10\r\nitem-${i.toString().padLeft(5, '0')}\r\n'].join()}',
      );
      final reader = RespReader();
      Object? reply = RespReader.incomplete;
      final watch = Stopwatch()..start();
      for (var at = 0; at < bytes.length; at += 16 * 1024) {
        reader.add(bytes.sublist(at, (at + 16 * 1024).clamp(0, bytes.length)));
        reply = reader.next();
      }
      watch.stop();

      expect((reply! as List<Object?>).length, count);
      expect(watch.elapsedMilliseconds, lessThan(300));
    });

    test('reads integers at the edges of 64 bits and null replies', () {
      final reader = RespReader()
        ..add(
          utf8.encode(
            ':9223372036854775807\r\n:-9223372036854775808\r\n'
            ':0\r\n\$-1\r\n*-1\r\n\$0\r\n\r\n',
          ),
        );

      expect(_all(reader), [
        9223372036854775807,
        -9223372036854775808,
        0,
        null,
        null,
        '',
      ]);
    });
  });

  group('RespReader facing a broken or hostile server', () {
    const malformed = {
      'a bulk length that overflows when its CRLF is added':
          '\$9223372036854775807\r\nab\r\n',
      'a bulk length past 64 bits': '\$99999999999999999999\r\nab\r\n',
      'an integer past 64 bits': ':9223372036854775808\r\n',
      'a negative bulk length other than -1': '\$-5\r\n',
      'a negative array count other than -1': '*-7\r\n',
      'a hexadecimal length': '\$0x2\r\nab\r\n',
      'a length with a sign': '\$+2\r\nab\r\n',
      'a length with a space': '\$ 2\r\nab\r\n',
      'an empty length': '\$\r\n',
      'a lone minus sign': ':-\r\n',
      'a carriage return without its line feed': ':12\rX\n',
      'a bulk string not followed by CRLF': '\$2\r\nabXY',
      'an unknown type byte': '%1\r\n',
    };
    for (final MapEntry(key: name, value: bytes) in malformed.entries) {
      test('refuses $name', () {
        final reader = RespReader()..add(latin1.encode(bytes));

        expect(reader.next, throwsA(isA<ValkeyUnavailable>()), reason: name);
      });
    }

    test('reads a bulk string that is not UTF-8 with replacement '
        'characters, and the reply after it', () {
      final reader = RespReader()
        ..add([...latin1.encode('*2\r\n\$3\r\n'), 0xff, 0x41, 0xc3])
        ..add(latin1.encode('\r\n:7\r\n+OK\r\n'));

      expect(_all(reader), [
        ['\u{fffd}A\u{fffd}', 7],
        'OK',
      ]);
    });

    test('refuses a bulk string larger than a reply may be, before '
        'its bytes arrive', () {
      final reader = RespReader(maxReplyBytes: 1024)
        ..add(utf8.encode('\$2048\r\n'));

      expect(reader.next, throwsA(isA<ValkeyUnavailable>()));
    });

    test('refuses an array whose items outgrow the reply limit', () {
      final reader = RespReader(maxReplyBytes: 1024)
        ..add(utf8.encode('*1000000\r\n'));
      Object? failure;
      for (var round = 0; round < 1000 && failure == null; round++) {
        reader.add(utf8.encode(':1\r\n' * 10));
        try {
          reader.next();
        } on ValkeyUnavailable catch (error) {
          failure = error;
        }
      }

      expect(failure, isA<ValkeyUnavailable>());
    });

    test('refuses a line that never ends', () {
      final reader = RespReader()..add(utf8.encode('+'));
      Object? failure;
      final chunk = utf8.encode('a' * 1024);
      for (var round = 0; round < 1000 && failure == null; round++) {
        reader.add(chunk);
        try {
          reader.next();
        } on ValkeyUnavailable catch (error) {
          failure = error;
        }
      }

      expect(failure, isA<ValkeyUnavailable>());
    });

    test('refuses arrays nested deeper than any command answers', () {
      final reader = RespReader()..add(utf8.encode('*1\r\n' * 100000));

      expect(reader.next, throwsA(isA<ValkeyUnavailable>()));
    });

    test('reads a long line dripped one byte at a time in linear time', () {
      final bytes = utf8.encode('-${'e' * 60000}\r\n');
      final reader = RespReader();
      Object? reply = RespReader.incomplete;
      final watch = Stopwatch()..start();
      for (final byte in bytes) {
        reader.add([byte]);
        reply = reader.next();
      }
      watch.stop();

      expect(reply, isA<ValkeyCommandFailure>());
      expect(watch.elapsedMilliseconds, lessThan(300));
    });
  });
}
