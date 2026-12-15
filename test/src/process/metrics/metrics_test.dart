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

import 'dart:isolate';

import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(Metrics.reset);

  test('writes a counter by its labels in the text format', () {
    Metrics.counter(
        'app_sent_total',
        help: 'Emails sent.',
        labels: ['template'],
      )
      ..add(['welcome'])
      ..add(['welcome'], 2)
      ..add(['reset']);

    expect(
      Metrics.render(),
      '# HELP app_sent_total Emails sent.\n'
      '# TYPE app_sent_total counter\n'
      'app_sent_total{template="welcome"} 3\n'
      'app_sent_total{template="reset"} 1\n',
    );
  });

  test('writes a gauge without labels, and its decimals', () {
    Metrics.gauge('app_load', help: 'Load.')
      ..set(2)
      ..add(-0.5);

    expect(Metrics.render(), endsWith('app_load 1.5\n'));
  });

  test('writes the cumulative buckets of a histogram, its sum and count', () {
    Metrics.histogram(
        'app_seconds',
        help: 'Time.',
        labels: ['step'],
        buckets: [0.1, 1],
      )
      ..observe(0.05, ['a'])
      ..observe(0.5, ['a'])
      ..observe(3, ['a']);

    expect(
      Metrics.render(),
      '# HELP app_seconds Time.\n'
      '# TYPE app_seconds histogram\n'
      'app_seconds_bucket{step="a",le="0.1"} 1\n'
      'app_seconds_bucket{step="a",le="1"} 2\n'
      'app_seconds_bucket{step="a",le="+Inf"} 3\n'
      'app_seconds_sum{step="a"} 3.55\n'
      'app_seconds_count{step="a"} 3\n',
    );
  });

  test('escapes a label value so that it cannot end its line', () {
    Metrics.counter(
      'app_total',
      help: 'Help with \\ and\nbreak.',
      labels: ['path'],
    ).add(['/a"b\\c\nd']);

    final text = Metrics.render();

    expect(text, contains(r'# HELP app_total Help with \\ and\nbreak.'));
    expect(text, contains(r'app_total{path="/a\"b\\c\nd"} 1'));
    expect(text.split('\n'), hasLength(4));
  });

  test('gives the same metric to a second declaration of the same shape', () {
    final first = Metrics.counter('app_total', help: 'A.', labels: ['x']);
    final second = Metrics.counter('app_total', help: 'A.', labels: ['x']);

    expect(second, same(first));
    expect(
      () => Metrics.counter('app_total', help: 'A.', labels: ['y']),
      throwsArgumentError,
    );
    expect(() => Metrics.gauge('app_total', help: 'A.'), throwsArgumentError);
  });

  test('refuses names, labels and buckets Prometheus would not read', () {
    expect(() => Metrics.counter('1app', help: 'A.'), throwsArgumentError);
    expect(() => Metrics.counter('app-total', help: 'A.'), throwsArgumentError);
    expect(
      () => Metrics.counter('app_total', help: 'A.', labels: ['__name']),
      throwsArgumentError,
    );
    expect(
      () => Metrics.histogram('app_seconds', help: 'A.', labels: ['le']),
      throwsArgumentError,
    );
    expect(
      () => Metrics.histogram('app_seconds', help: 'A.', buckets: [1, 1]),
      throwsArgumentError,
    );
    expect(
      () => Metrics.histogram('app_seconds', help: 'A.', buckets: []),
      throwsArgumentError,
    );
  });

  test('refuses a call that gives the wrong number of label values', () {
    final counter = Metrics.counter('app_total', help: 'A.', labels: ['x']);

    expect(counter.add, throwsArgumentError);
    expect(() => counter.add(['a', 'b']), throwsArgumentError);
    expect(() => counter.add(['a'], -1), throwsArgumentError);
  });

  test('counts past its most series under other, with one warning', () {
    final log = LogRecorder();
    Logger.configure(sink: log.call, format: LogFormat.json);
    addTearDown(Logger.reset);
    final counter = Metrics.counter('app_total', help: 'A.', labels: ['id']);

    for (var index = 0; index < Metrics.maxSeries + 5; index++) {
      counter.add(['$index']);
    }

    final page = Metrics.render();
    final series = page
        .split('\n')
        .where(
          (line) => line.startsWith('app_total{'),
        );
    expect(series, hasLength(Metrics.maxSeries + 1));
    expect(page, endsWith('app_total{id="other"} 5\n'));
    expect(log.entries.single['metric'], 'app_total');
  });

  test('counts every isolate of the process into the same metrics', () async {
    final counter = Metrics.counter('app_total', help: 'A.', labels: ['x'])..add(['a']);

    await Isolate.run(
      () => Metrics.counter('app_total', help: 'A.', labels: ['x'])
        ..add(['a'], 2)
        ..add(['b']),
    );
    counter.add(['b']);

    expect(
      Metrics.render(),
      contains('app_total{x="a"} 3\napp_total{x="b"} 2\n'),
    );
  });

  test('ends the page with the text appended to it', () {
    Metrics.counter('app_total', help: 'A.').add();
    Metrics.appended = () => '# engine\n';
    addTearDown(() => Metrics.appended = null);

    final page = Metrics.render();

    expect(page, endsWith('app_total 1\n# engine\n'));
  });
}
