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

import 'dart:async';

import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/loop/polling_loop.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

final class _Down implements Exception {
  const _Down();
}

void main() {
  late LogRecorder log;

  setUp(() {
    log = LogRecorder();
    Logger.configure(sink: log.call, format: LogFormat.json);
  });
  tearDown(Logger.reset);

  List<String> messages() => [
    for (final entry in log.entries) '${entry['message']}',
  ];

  test('doubles the wait after each failure, up to its maximum', () {
    expect(PollingLoop.backoff(1), PollingLoop.pause);
    expect(PollingLoop.backoff(2), PollingLoop.pause * 2);
    expect(PollingLoop.backoff(7), PollingLoop.maxPause);
    expect(PollingLoop.backoff(40), PollingLoop.maxPause);
  });

  test('runs turns until stopped, and lets the turn in progress end', () async {
    var turns = 0;
    var inProgress = false;
    final loop = PollingLoop(
      failure: 'down',
      recovery: 'up',
      turn: () async {
        inProgress = true;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        turns++;
        inProgress = false;
        return Duration.zero;
      },
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await loop.stop();
    final stoppedAt = turns;
    expect(inProgress, isFalse);
    expect(turns, greaterThanOrEqualTo(3));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(turns, stoppedAt, reason: 'no turn runs after stop');
  });

  test(
    'keeps running after failures, logging the first and the recovery once',
    () async {
      var turns = 0;
      final loop = PollingLoop(
        failure: 'thing not reached',
        recovery: 'thing reached again',
        fields: const {'queue': 'emails'},
        turn: () async {
          turns++;
          if (turns <= 2) throw const _Down();
          return const Duration(milliseconds: 10);
        },
      )..start();
      while (turns < 4) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await loop.stop();
      expect(messages(), ['thing not reached', 'thing reached again']);
      expect(log.entries.first['queue'], 'emails');
    },
  );

  test(
    'survives a turn that throws an Error, and logs it as an error',
    () async {
      var turns = 0;
      final loop = PollingLoop(
        failure: 'broken',
        recovery: 'mended',
        turn: () async {
          turns++;
          if (turns == 1) throw StateError('a bug in the turn');
          return Duration.zero;
        },
      )..start();
      await Future<void>.delayed(PollingLoop.pause * 2);
      await loop.stop().timeout(const Duration(seconds: 2));
      expect(turns, greaterThan(1), reason: 'the loop went on after the Error');
      final broken = log.entries.firstWhere((e) => e['message'] == 'broken');
      expect(broken['severity'], 'ERROR');
      expect(messages(), contains('mended'));
    },
  );

  test('stops at once while it waits between two turns', () async {
    var turns = 0;
    final loop = PollingLoop(
      failure: 'down',
      recovery: 'up',
      turn: () async {
        turns++;
        return const Duration(minutes: 10);
      },
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final stopping = Stopwatch()..start();
    await loop.stop().timeout(const Duration(seconds: 5));
    expect(stopping.elapsed, lessThan(const Duration(seconds: 1)));
    expect(turns, 1);
  });

  test('stops at once while it backs off after a failure', () async {
    final loop = PollingLoop(
      failure: 'down',
      recovery: 'up',
      turn: () async => throw const _Down(),
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final stopping = Stopwatch()..start();
    await loop.stop().timeout(const Duration(seconds: 5));
    expect(stopping.elapsed, lessThan(PollingLoop.pause ~/ 2));
  });

  test('runs a turn again at once when started right after a stop', () async {
    var turns = 0;
    final loop = PollingLoop(
      failure: 'down',
      recovery: 'up',
      turn: () async {
        turns++;
        return const Duration(minutes: 10);
      },
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await loop.stop();
    loop.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await loop.stop();
    expect(turns, 2);
  });

  test('runs one loop only when started again right after a stop', () async {
    var running = 0;
    var most = 0;
    final loop = PollingLoop(
      failure: 'down',
      recovery: 'up',
      turn: () async {
        running++;
        if (running > most) most = running;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        running--;
        return Duration.zero;
      },
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    unawaited(loop.stop());
    loop.start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await loop.stop();
    expect(most, 1, reason: 'two turns never overlap');
  });
}
