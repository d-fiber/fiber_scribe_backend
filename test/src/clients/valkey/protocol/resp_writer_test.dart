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
import 'package:scribe/src/clients/valkey/protocol/resp_writer.dart';
import 'package:test/test.dart';

void main() {
  group('RespWriter', () {
    test('writes the bytes of a command of ASCII arguments', () {
      expect(
        latin1.decode(RespWriter.encode(['SET', 'key', 'value', 'PX', 60000])),
        '*5\r\n\$3\r\nSET\r\n\$3\r\nkey\r\n\$5\r\nvalue\r\n'
        '\$2\r\nPX\r\n\$5\r\n60000\r\n',
      );
    });

    test('counts the UTF-8 bytes of a text, not its characters', () {
      expect(
        RespWriter.encode(['SET', 'clé', '😀']),
        utf8.encode('*3\r\n\$3\r\nSET\r\n\$4\r\nclé\r\n\$4\r\n😀\r\n'),
      );
    });

    test('keeps each argument whole, whatever bytes it holds', () {
      final arguments = <Object>[
        'SET',
        'a\r\n*1\r\n\$8\r\nFLUSHALL\r\n',
        '',
        -42,
        0,
        9223372036854775807,
        'x' * 100000,
        'ü' * 1000,
      ];
      final reader = RespReader()..add(RespWriter.encode(arguments));

      expect(reader.next(), [for (final argument in arguments) '$argument']);
      expect(reader.isEmpty, isTrue);
    });

    test('writes bytes as they are', () {
      expect(
        RespWriter.encode([
          'SET',
          [0, 255, 13, 10],
        ]),
        [
          ...latin1.encode('*2\r\n\$3\r\nSET\r\n\$4\r\n'),
          0,
          255,
          13,
          10,
          13,
          10,
        ],
      );
    });

    test('refuses an argument that is neither text, integer nor bytes', () {
      expect(() => RespWriter.encode(['SET', 1.5]), throwsArgumentError);
    });
  });
}
