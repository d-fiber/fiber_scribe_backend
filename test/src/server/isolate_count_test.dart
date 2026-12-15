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

import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/server/isolate_count.dart';
import 'package:test/test.dart';

void main() {
  group('serverIsolates', () {
    test('takes ISOLATES when it is set', () {
      expect(serverIsolates(Environment({'ISOLATES': '1'})), 1);
      expect(serverIsolates(Environment({'ISOLATES': '4'})), 4);
      expect(serverIsolates(Environment({'ISOLATES': '64'})), 64);
    });

    test('serves on the processors the process may use without ISOLATES', () {
      expect(
        serverIsolates(Environment({})),
        allOf(greaterThanOrEqualTo(1), lessThanOrEqualTo(maxIsolates)),
      );
      expect(serverIsolates(Environment({})), availableProcessors());
    });

    test('refuses an ISOLATES out of 1 to 64, or not a number', () {
      for (final value in ['0', '-2', '65', 'many']) {
        expect(
          () => serverIsolates(Environment({'ISOLATES': value})),
          throwsA(
            isA<ConfigurationError>().having(
              (error) => error.message,
              'message',
              contains('ISOLATES'),
            ),
          ),
          reason: value,
        );
      }
    });
  });

  group('cpuQuota', () {
    test('rounds the quota of cpu.max up to whole processors', () {
      expect(cpuQuota('200000 100000\n'), 2);
      expect(cpuQuota('150000 100000'), 2);
      expect(cpuQuota('50000 100000'), 1);
    });

    test('reads no quota from max or from text it does not know', () {
      expect(cpuQuota('max 100000'), isNull);
      expect(cpuQuota(''), isNull);
      expect(cpuQuota('0 100000'), isNull);
      expect(cpuQuota('1 2 3'), isNull);
    });
  });

  group('availableProcessors', () {
    test('caps the processors of the machine at the cgroup quota', () async {
      final folder = await Directory.systemTemp.createTemp('cpu_max');
      addTearDown(() => folder.delete(recursive: true));
      final cpuMax = File('${folder.path}/cpu.max')..writeAsStringSync('100000 100000\n');

      expect(availableProcessors(cpuMaxPath: cpuMax.path), 1);
    });

    test('counts the processors of the machine without a cgroup file', () {
      expect(
        availableProcessors(cpuMaxPath: '/nonexistent/cpu.max'),
        Platform.numberOfProcessors,
      );
    });
  });
}
