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

import 'package:engine/services.dart' show valkeyCommandSlot, valkeyKeySlot;
import 'package:test/test.dart';

import '../../../support/clients.dart';

Matcher _refusedWith(String code) => throwsA(
  isA<ValkeyCommandFailure>().having(
    (error) => error.message,
    'message',
    startsWith(code),
  ),
);

void main() {
  group('valkeyKeySlot', () {
    test('matches the slots Valkey gives the known keys', () {
      expect(valkeyKeySlot('123456789'), 12739);
      expect(valkeyKeySlot('foo'), 12182);
      expect(valkeyKeySlot('bar'), 5061);
      expect(valkeyKeySlot(''), 0);
    });

    test('hashes only the first hash tag of a key', () {
      expect(valkeyKeySlot('{user1000}.following'), valkeyKeySlot('user1000'));
      expect(valkeyKeySlot('{user1000}.followers'), valkeyKeySlot('user1000'));
      expect(valkeyKeySlot('foo{bar}{zap}'), valkeyKeySlot('bar'));
      expect(valkeyKeySlot('foo{{bar}}zap'), valkeyKeySlot('{bar'));
    });

    test('hashes the whole key when its first braces are empty', () {
      expect(valkeyKeySlot('foo{}{bar}'), isNot(valkeyKeySlot('bar')));
      expect(
        valkeyKeySlot('foo{}{bar}'),
        valkeyKeySlot(utf8.encode('foo{}{bar}')),
      );
    });

    test('hashes an int as its digits and a text as its UTF-8 bytes', () {
      expect(valkeyKeySlot(42), valkeyKeySlot('42'));
      expect(valkeyKeySlot('clé'), valkeyKeySlot(utf8.encode('clé')));
    });
  });

  group('valkeyCommandSlot', () {
    test('is null for a command without key', () {
      expect(valkeyCommandSlot(['PING']), isNull);
      expect(valkeyCommandSlot(['PUBLISH', 'news', 'hello']), isNull);
      expect(valkeyCommandSlot(['CLIENT', 'ID']), isNull);
    });

    test('is the slot of the first argument by default', () {
      expect(valkeyCommandSlot(['GET', 'foo']), 12182);
      expect(valkeyCommandSlot(['set', 'bar', 'value']), 5061);
    });

    test('reads the counted keys of a script, not its arguments', () {
      expect(valkeyCommandSlot(['EVAL', 'return 1', 1, 'foo', 'bar']), 12182);
      expect(valkeyCommandSlot(['EVALSHA', 'abc', 0, 'foo']), isNull);
    });

    test('reads the streams of a read, not their ids', () {
      expect(
        valkeyCommandSlot([
          'XREADGROUP',
          'GROUP',
          'g',
          'c',
          'COUNT',
          10,
          'STREAMS',
          'foo',
          '>',
        ]),
        12182,
      );
    });

    test('takes the keys of MSET and leaves its values', () {
      expect(
        valkeyCommandSlot(['MSET', '{t}a', 'foo', '{t}b', 'bar']),
        valkeyKeySlot('t'),
      );
    });

    test('accepts keys that share a hash tag', () {
      expect(
        valkeyCommandSlot(['MGET', '{user:1}:name', '{user:1}:mail']),
        valkeyKeySlot('user:1'),
      );
    });

    test('refuses keys that hash apart, before anything is sent', () {
      expect(
        () => valkeyCommandSlot(['MGET', 'foo', 'bar']),
        _refusedWith('CROSSSLOT'),
      );
      expect(
        () => valkeyCommandSlot(['EVAL', 'return 1', 2, 'foo', 'bar']),
        _refusedWith('CROSSSLOT'),
      );
      expect(
        () => valkeyCommandSlot(['BLPOP', 'foo', 'bar', 5]),
        _refusedWith('CROSSSLOT'),
      );
    });

    test('refuses a command that acts on one node', () {
      for (final command in [
        ['SCAN', 0, 'MATCH', 'cache:*'],
        ['FLUSHDB'],
        ['SCRIPT', 'LOAD', 'return 1'],
        ['MULTI'],
      ]) {
        expect(
          () => valkeyCommandSlot(command),
          _refusedWith('ERR'),
          reason: '$command',
        );
      }
    });
  });
}
