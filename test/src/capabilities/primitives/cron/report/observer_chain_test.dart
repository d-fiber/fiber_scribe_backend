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
import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/report/observer_chain.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

final class _Recorder implements CronObserver {
  _Recorder(this.name, this.heard);

  final String name;
  final List<String> heard;

  @override
  Future<void> hear(CronNews news) async => heard.add(switch (news) {
    TryStarted() => '$name started',
    TryRetried() => '$name retried',
    TryEnded(:final outcome) => '$name ${outcome.status.name}',
    TrySkipped(:final reason) => '$name ${reason.name}',
  });
}

final class _Faulty implements CronObserver {
  const _Faulty();

  @override
  Future<void> hear(CronNews news) async => throw StateError('faulty observer');
}

void main() {
  test('tells each observer in its order, for every kind of news', () async {
    final heard = <String>[];
    final chain = ObserverChain([
      _Recorder('log', heard),
      _Recorder('state', heard),
    ]);
    final attempt = CronTry(
      CronClientBuilder('chained')
        ..schedule(Schedule.every(const Duration(minutes: 1)))
        ..run((_) async {}),
      DateTime.utc(2026, 10, 1, 9),
    );
    final at = DateTime.utc(2026, 10, 1, 9);
    await chain.hear(TryStarted(attempt, at));
    await chain.hear(
      TryRetried(
        attempt,
        Failed(at, at, StateError('x'), StackTrace.empty),
        at,
      ),
    );
    await chain.hear(TryEnded(attempt, Succeeded(at, at)));
    await chain.hear(TrySkipped(attempt, CronSkip.paused));
    expect(heard, [
      'log started',
      'state started',
      'log retried',
      'state retried',
      'log succeeded',
      'state succeeded',
      'log paused',
      'state paused',
    ]);
  });

  test(
    'tells the next observers when one throws, and logs it as an error',
    () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);
      final heard = <String>[];
      final chain = ObserverChain([const _Faulty(), _Recorder('state', heard)]);
      final attempt = CronTry(
        CronClientBuilder('faulty')
          ..schedule(Schedule.every(const Duration(minutes: 1)))
          ..run((_) async {}),
        DateTime.utc(2026, 10, 1, 9),
      );
      final at = DateTime.utc(2026, 10, 1, 9);
      await chain.hear(TryStarted(attempt, at));
      await chain.hear(TryEnded(attempt, Succeeded(at, at)));
      await chain.hear(TrySkipped(attempt, CronSkip.paused));
      expect(heard, ['state started', 'state succeeded', 'state paused']);
      expect(
        log.entries.where(
          (e) => e['severity'] == 'ERROR' && e['stack_trace'] != null,
        ),
        hasLength(3),
      );
    },
  );
}
