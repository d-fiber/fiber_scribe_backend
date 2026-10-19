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

import 'package:engine/kit.dart';

/// The kind of a metric, as the text format of Prometheus names it after
/// `# TYPE`.
enum MetricKind {
  /// A count that only goes up.
  counter,

  /// A value that goes up and down.
  gauge,

  /// Observations counted by bucket.
  histogram,
}

/// The numbers of the metrics of one isolate, or of several added up, at
/// one moment.
///
/// It holds only strings and numbers, so an isolate sends it to another
/// as it is: `MetricsHub` gathers one per isolate, adds them up with
/// [MetricsSnapshot.merge], and the scraped isolate answers with [render].
///
/// ```dart
/// final process = MetricsSnapshot.merge([first, second]);
/// final text = process.render();
/// ```
final class MetricsSnapshot {
  /// The snapshot of [families], in the order they are written, followed
  /// by [appended].
  const MetricsSnapshot(this.families, {this.appended = ''});

  /// [snapshots] added up: the series that carry the same name and labels
  /// are summed, number by number, and the others are kept as they are.
  ///
  /// A metric declared as one kind in an isolate and as another in a
  /// second keeps the first and drops the second, which cannot happen to
  /// isolates that run the same code.
  factory MetricsSnapshot.merge(List<MetricsSnapshot> snapshots) {
    final merged = <String, MetricFamily>{};
    for (final snapshot in snapshots) {
      for (final family in snapshot.families) {
        final kept = merged[family.name];
        if (kept == null) {
          merged[family.name] = family._copy();
        } else if (kept.kind == family.kind &&
            kept.bounds.length == family.bounds.length) {
          kept._add(family);
        }
      }
    }
    return MetricsSnapshot([...merged.values]);
  }

  /// The metrics of this snapshot, in the order they are written.
  final List<MetricFamily> families;

  /// Text already in the format of Prometheus that [render] writes after
  /// [families], empty by default: the metrics of the engine, which counts
  /// its own requests and writes them itself, with names no family of
  /// scribe takes. [MetricsSnapshot.merge] keeps none of it, since only the isolate that
  /// started the engine adds it.
  final String appended;

  /// The text format of Prometheus, version 0.0.4, of every metric: its
  /// `# HELP` and `# TYPE` lines, then one line per series, and for a
  /// histogram its cumulative buckets, its sum and its count, then
  /// [appended].
  ///
  /// The page is written by `renderPrometheus`, in the kit of
  /// `scribe/core`, so that a TypeScript server writes the same page for
  /// the same numbers, its escaping and its numbers included.
  ///
  /// ```dart
  /// snapshot.render();
  /// // # HELP scribe_http_requests_total Requests answered.
  /// // # TYPE scribe_http_requests_total counter
  /// // scribe_http_requests_total{method="GET",route="/",status="2xx"} 3
  /// ```
  String render() =>
      renderPrometheus([for (final family in families) family._exposed()]) +
      appended;
}

/// One metric of a [MetricsSnapshot]: its name, its help, its kind, the
/// bounds of its buckets, its label names and the numbers of each series.
final class MetricFamily {
  /// The metric [name] of [kind], described by [help], whose series are
  /// [series], told apart by the label names [labels], with the upper
  /// bounds [bounds] when it is a histogram.
  MetricFamily({
    required this.name,
    required this.help,
    required this.kind,
    required this.bounds,
    required this.labels,
    required this.series,
  });

  /// The name of the metric.
  final String name;

  /// The sentence written after `# HELP`.
  final String help;

  /// The kind of the metric.
  final MetricKind kind;

  /// The upper bounds of the buckets of a histogram, empty for the other
  /// kinds.
  final List<double> bounds;

  /// The names of the labels, in the order each series gives its values.
  final List<String> labels;

  /// Each series, by the key [seriesKey] gives the values of its labels.
  final Map<String, MetricSeries> series;

  /// A copy of this family whose numbers [_add] may change.
  MetricFamily _copy() => MetricFamily(
    name: name,
    help: help,
    kind: kind,
    bounds: bounds,
    labels: labels,
    series: {
      for (final MapEntry(:key, :value) in series.entries) key: value._copy(),
    },
  );

  /// Adds the numbers of [other], a family of the same metric, to those of
  /// this one.
  void _add(MetricFamily other) {
    for (final MapEntry(:key, :value) in other.series.entries) {
      final kept = series[key];
      if (kept == null) {
        series[key] = value._copy();
        continue;
      }
      for (var index = 0; index < kept.numbers.length; index++) {
        kept.numbers[index] += value.numbers[index];
      }
    }
  }

  /// This family as the kit writes it.
  PrometheusFamily _exposed() => PrometheusFamily(
    name: name,
    help: help,
    kind: switch (kind) {
      MetricKind.counter => PrometheusKind.counter,
      MetricKind.gauge => PrometheusKind.gauge,
      MetricKind.histogram => PrometheusKind.histogram,
    },
    bounds: bounds,
    labels: labels,
    series: [
      for (final value in series.values)
        PrometheusSeries(value.values, value.numbers),
    ],
  );
}

/// One series of a [MetricFamily]: the values of its labels and its
/// numbers.
final class MetricSeries {
  /// The series whose labels take [values], holding [numbers].
  MetricSeries(this.values, this.numbers);

  /// The value of each label, in the order of the label names of its
  /// family.
  final List<String> values;

  /// A counter or a gauge holds its value; a histogram holds its count per
  /// bucket, not cumulative, then the count past the last bound, the sum
  /// and the number of its observations.
  final List<double> numbers;

  /// A copy of this series whose numbers may change.
  MetricSeries _copy() => MetricSeries(values, List.of(numbers));
}

/// The key of the series whose labels take [values], the same in every
/// isolate, so that [MetricsSnapshot.merge] adds up the same series.
///
/// The key tells apart any two lists of the same length: a single value is
/// its own key, and several are each written after their length, so that
/// `['a:b', 'c']` and `['a', 'b:c']` do not meet. It only identifies a
/// series; the page escapes the values when it writes them.
///
/// ```dart
/// seriesKey([]); // ''
/// seriesKey(['GET']); // 'GET'
/// seriesKey(['GET', '/']); // '3:GET1:/'
/// ```
String seriesKey(List<String> values) => switch (values) {
  [] => '',
  [final value] => value,
  _ => values.map((value) => '${value.length}:$value').join(),
};
