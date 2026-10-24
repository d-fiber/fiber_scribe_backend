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
import 'dart:isolate';

import 'package:scribe/src/process/metrics/metrics.dart';
import 'package:scribe/src/process/metrics/metrics_hub.dart';
import 'package:test/test.dart';

Future<void> _member((SendPort, SendPort) start) async {
  final (hub, events) = start;
  final commands = ReceivePort();
  MetricsHub.join(hub);
  Metrics.counter('app_total', help: 'A.').add(const [], 2);
  events.send(commands.sendPort);
  await for (final command in commands) {
    if (command == 'gather') {
      try {
        events.send((await MetricsHub.gather()).render());
      } on TimeoutException {
        events.send('timeout');
      }
    } else {
      break;
    }
  }
  MetricsHub.close();
  commands.close();
}

Future<SendPort> _startMember(SendPort hub, ReceivePort events) async {
  await Isolate.spawn(_member, (hub, events.sendPort));
  final commands = await events.first as SendPort;
  while (MetricsHub.members == 0) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return commands;
}

void main() {
  setUp(Metrics.reset);
  tearDown(MetricsHub.close);

  test('gathers this isolate alone when no hub is open', () async {
    Metrics.counter('app_total', help: 'A.').add();

    final snapshot = await MetricsHub.gather();

    expect(snapshot.render(), contains('app_total 1\n'));
  });

  test('adds up the isolates that joined, from the hub and from a '
      'member', () async {
    final hub = MetricsHub.open();
    Metrics.counter('app_total', help: 'A.').add();
    final events = ReceivePort();
    addTearDown(events.close);
    final answers = StreamIterator(events);
    await Isolate.spawn(_member, (hub, events.sendPort));
    await answers.moveNext();
    final commands = answers.current as SendPort;
    while (MetricsHub.members == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final atHub = (await MetricsHub.gather()).render();
    commands.send('gather');
    await answers.moveNext();
    final atMember = answers.current as String;
    commands.send('stop');

    expect(atHub, contains('app_total 3\n'));
    expect(atMember, contains('app_total 3\n'));
  });

  test('fails a gathering while a member does not answer in time, at the '
      'hub and from a member, and keeps asking it', () async {
    final hub = MetricsHub.open();
    final silent = ReceivePort();
    addTearDown(silent.close);
    hub.send(silent.sendPort);
    while (MetricsHub.members == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final events = ReceivePort();
    addTearDown(events.close);
    final answers = StreamIterator(events);
    await Isolate.spawn(_member, (hub, events.sendPort));
    await answers.moveNext();
    final commands = answers.current as SendPort;
    while (MetricsHub.members < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    await expectLater(MetricsHub.gather(), throwsA(isA<TimeoutException>()));
    commands.send('gather');
    final fromMember = await answers.moveNext().then((_) => answers.current);
    commands.send('stop');

    expect(fromMember, 'timeout');
    expect(MetricsHub.members, greaterThanOrEqualTo(1));
  });

  test('leaves out a member that ended', () async {
    final hub = MetricsHub.open();
    Metrics.counter('app_total', help: 'A.').add();
    final events = ReceivePort();
    final commands = await _startMember(hub, events);
    events.close();
    commands.send('stop');
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final snapshot = await MetricsHub.gather();

    expect(snapshot.render(), contains('app_total 1\n'));
    expect(MetricsHub.members, 0);
  });
}
