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

import 'package:meta/meta.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/process/metrics/metrics_snapshot.dart';

/// The metrics of this isolate: counters, gauges and histograms, by name,
/// written in the text format Prometheus reads.
///
/// A server that serves hundreds of thousands of users is watched by
/// numbers, not by reading its log: how many requests each route answers,
/// how long they take, how many fail. Every hosting target reads the text
/// format of Prometheus, Google Managed Prometheus, Amazon Managed
/// Prometheus and a Prometheus of one's own alike, so a project that moves
/// keeps its dashboards. A metric is a map of numbers; the page is written
/// by the kit of `scribe/core`, so that a TypeScript server writes the same
/// one.
///
/// A metric is declared once, by [counter], [gauge] or [histogram], with
/// the names of its labels, and each call that records gives the values of
/// those labels, in the same order. Every distinct set of values is a
/// series kept for the life of the isolate, so a label takes values from a
/// small set, such as a route template or a status class, never a raw
/// path, an identifier or an address. A metric holds at most [maxSeries]
/// series; past that, a new set of values is counted in the series whose
/// every label is `other`, so a label fed by mistake from user input costs
/// memory once and never again.
///
/// Each isolate of a production server keeps its own registry, and
/// `MetricsHub` adds them up when the metrics are read.
///
/// ```dart
/// final sent = Metrics.counter(
///   'app_emails_sent_total',
///   help: 'Emails handed to the mail provider.',
///   labels: ['template'],
/// );
/// sent.add(['welcome']);
/// Metrics.snapshot().render();
/// // # HELP app_emails_sent_total Emails handed to the mail provider.
/// // # TYPE app_emails_sent_total counter
/// // app_emails_sent_total{template="welcome"} 1
/// ```
abstract final class Metrics {
  /// The most series a metric holds, 1000, past which a new set of label
  /// values is counted under `other`.
  static const int maxSeries = 1000;

  /// The upper bounds of the buckets of a histogram by default, in
  /// seconds, those of the clients of Prometheus: from 5 milliseconds to
  /// 10 seconds.
  static const List<double> defaultBuckets = [
    0.005,
    0.01,
    0.025,
    0.05,
    0.1,
    0.25,
    0.5,
    1,
    2.5,
    5,
    10,
  ];

  /// The metrics declared in this isolate, by name, in declaration order.
  static final Map<String, Metric> _metrics = {};

  /// The counter [name], declared with [help] and the label names [labels]
  /// on its first call, and the same counter on the next.
  ///
  /// A counter only goes up, such as a number of requests; its name ends
  /// in `_total`, as Prometheus names counters.
  ///
  /// Throws an [ArgumentError] when [name] or a label is not a name
  /// Prometheus accepts, or when [name] is already declared as another
  /// kind or with other labels.
  static Counter counter(
    String name, {
    required String help,
    List<String> labels = const [],
  }) => _declare(name, () => Counter._(name, help, labels));

  /// The gauge [name], declared with [help] and [labels] on its first
  /// call, and the same gauge on the next.
  ///
  /// A gauge goes up and down, such as the number of requests in flight.
  /// The registries of the isolates of a process add up, so a gauge
  /// measures what each isolate holds a share of.
  ///
  /// Throws what [counter] throws.
  static Gauge gauge(
    String name, {
    required String help,
    List<String> labels = const [],
  }) => _declare(name, () => Gauge._(name, help, labels));

  /// The histogram [name], declared with [help], [labels] and the upper
  /// bounds [buckets] on its first call, and the same histogram on the
  /// next.
  ///
  /// A histogram counts observations by bucket, such as the duration of a
  /// request in seconds, so that a percentile can be computed over any
  /// window. The buckets are fixed, which keeps a series to a few numbers
  /// whatever the number of observations.
  ///
  /// Throws what [counter] throws, and an [ArgumentError] when [buckets]
  /// is empty, not increasing or not finite, or when a label is `le`.
  static Histogram histogram(
    String name, {
    required String help,
    List<String> labels = const [],
    List<double> buckets = defaultBuckets,
  }) => _declare(name, () => Histogram._(name, help, labels, buckets));

  /// Every metric of this isolate, as numbers an isolate can send.
  static MetricsSnapshot snapshot() => MetricsSnapshot([
    for (final metric in _metrics.values) metric._family(),
  ]);

  /// Forgets every metric, for a test that starts from none.
  @visibleForTesting
  static void reset() => _metrics.clear();

  /// The metric [name] when it is declared as [create] would declare it,
  /// or the metric [create] makes when [name] is new.
  static M _declare<M extends Metric>(String name, M Function() create) {
    final declared = _metrics[name];
    final wanted = create();
    if (declared == null) return _metrics[name] = wanted;
    if (declared is! M || !declared._sameShape(wanted)) {
      throw ArgumentError.value(
        name,
        'name',
        'is already declared as another metric',
      );
    }
    return declared;
  }
}

/// A metric of [Metrics]: its name, its help, its label names and its
/// series.
sealed class Metric {
  /// A metric named [name], described by [help], whose series are told
  /// apart by the label names [labels].
  ///
  /// Throws an [ArgumentError] when [name] or a label is not a name
  /// Prometheus accepts.
  Metric(this.name, this.help, List<String> labels)
    : labels = List.unmodifiable(labels) {
    if (!_isName(name, colon: true)) {
      throw ArgumentError.value(name, 'name', 'is not a metric name');
    }
    for (final label in labels) {
      if (!_isName(label, colon: false) || label.startsWith('__')) {
        throw ArgumentError.value(label, 'labels', 'is not a label name');
      }
    }
  }

  /// The name of this metric, such as `scribe_http_requests_total`.
  final String name;

  /// The sentence the exposition writes after `# HELP`.
  final String help;

  /// The names of the labels of this metric, in the order each call gives
  /// their values.
  final List<String> labels;

  /// The kind of this metric, as the exposition writes it after `# TYPE`.
  MetricKind get _kind;

  /// Each series, by the key [seriesKey] gives the values of its labels.
  final Map<String, MetricSeries> _series = {};

  /// Whether the warning that this metric holds [Metrics.maxSeries]
  /// series was written.
  bool _warned = false;

  /// Whether [other] has the kind, the labels and the buckets of this
  /// metric.
  bool _sameShape(Metric other) =>
      other._kind == _kind &&
      _sameList(other.labels, labels) &&
      _sameList(other._bounds, _bounds);

  /// The upper bounds of the buckets of this metric, empty unless it is a
  /// histogram.
  List<double> get _bounds => const [];

  /// How many numbers a series of this metric holds.
  int get _width => 1;

  /// The numbers of the series of [values], created at zero on first use.
  ///
  /// Throws an [ArgumentError] when [values] does not give one value per
  /// label.
  List<double> _numbers(List<String> values) {
    if (values.length != labels.length) {
      throw ArgumentError.value(
        values,
        'labels',
        'gives ${values.length} values for ${labels.length} labels',
      );
    }
    final key = seriesKey(values);
    if (_series[key] case final series?) return series.numbers;
    if (_series.length < Metrics.maxSeries) {
      return (_series[key] = _created(values)).numbers;
    }
    if (!_warned) {
      _warned = true;
      _log.warning(
        'metric holds its most series, others are counted under other',
        fields: {'metric': name, 'series': Metrics.maxSeries},
      );
    }
    final other = [for (final _ in labels) 'other'];
    return _series.putIfAbsent(seriesKey(other), () => _created(other)).numbers;
  }

  /// A series of [values] whose numbers are all zero.
  MetricSeries _created(List<String> values) =>
      MetricSeries(List.unmodifiable(values), List.filled(_width, 0));

  /// This metric as numbers an isolate can send.
  MetricFamily _family() => MetricFamily(
    name: name,
    help: help,
    kind: _kind,
    bounds: _bounds,
    labels: labels,
    series: {
      for (final MapEntry(:key, :value) in _series.entries)
        key: MetricSeries(value.values, List.of(value.numbers)),
    },
  );
}

/// A count that only goes up, such as the number of requests answered.
///
/// ```dart
/// Metrics.counter('app_signups_total', help: 'Accounts created.').add();
/// ```
final class Counter extends Metric {
  /// The counter [name], with [help] and [labels].
  Counter._(super.name, super.help, super.labels);

  @override
  MetricKind get _kind => MetricKind.counter;

  /// Adds [amount], one by default, to the series of [values].
  ///
  /// Throws an [ArgumentError] when [amount] is negative, since a counter
  /// that goes down reads as a restart of the server.
  void add([List<String> values = const [], num amount = 1]) {
    if (amount < 0) {
      throw ArgumentError.value(amount, 'amount', 'must be 0 or more');
    }
    _numbers(values)[0] += amount;
  }
}

/// A value that goes up and down, such as the number of requests in
/// flight.
///
/// ```dart
/// final inFlight = Metrics.gauge('app_jobs_running', help: 'Jobs running.');
/// inFlight.add(1);
/// inFlight.add(-1);
/// ```
final class Gauge extends Metric {
  /// The gauge [name], with [help] and [labels].
  Gauge._(super.name, super.help, super.labels);

  @override
  MetricKind get _kind => MetricKind.gauge;

  /// Sets the series of [values] to [value].
  void set(num value, [List<String> values = const []]) {
    _numbers(values)[0] = value.toDouble();
  }

  /// Adds [delta], which may be negative, to the series of [values].
  void add(num delta, [List<String> values = const []]) {
    _numbers(values)[0] += delta;
  }
}

/// Observations counted by bucket, such as the durations of requests.
///
/// A series holds one count per bucket, then the count of observations
/// past the last bound, their sum and their number, so its size does not
/// grow with the number of observations.
///
/// ```dart
/// final duration = Metrics.histogram(
///   'app_export_seconds',
///   help: 'Time to build an export.',
/// );
/// duration.observe(0.42);
/// ```
final class Histogram extends Metric {
  /// The histogram [name], with [help], [labels] and the upper bounds
  /// [buckets].
  Histogram._(super.name, super.help, super.labels, List<double> buckets)
    : _upperBounds = List.unmodifiable(buckets) {
    if (labels.contains('le')) {
      throw ArgumentError.value('le', 'labels', 'is the label of a bucket');
    }
    if (buckets.isEmpty) {
      throw ArgumentError.value(buckets, 'buckets', 'must not be empty');
    }
    for (var index = 0; index < buckets.length; index++) {
      final bound = buckets[index];
      if (!bound.isFinite || (index > 0 && bound <= buckets[index - 1])) {
        throw ArgumentError.value(
          buckets,
          'buckets',
          'must be finite and increasing',
        );
      }
    }
  }

  /// The upper bounds of the buckets, increasing.
  final List<double> _upperBounds;

  @override
  MetricKind get _kind => MetricKind.histogram;

  @override
  List<double> get _bounds => _upperBounds;

  @override
  int get _width => _upperBounds.length + 3;

  /// Counts [value] in its bucket of the series of [values], and in the
  /// sum and the number of that series.
  void observe(num value, [List<String> values = const []]) {
    final numbers = _numbers(values);
    var bucket = 0;
    while (bucket < _upperBounds.length && value > _upperBounds[bucket]) {
      bucket++;
    }
    numbers[bucket] += 1;
    numbers[_upperBounds.length + 1] += value;
    numbers[_upperBounds.length + 2] += 1;
  }
}

/// Whether [text] is a name Prometheus accepts: a letter or `_`, then
/// letters, digits and `_`, with `:` too when [colon], as in a metric
/// name.
bool _isName(String text, {required bool colon}) {
  if (text.isEmpty) return false;
  for (var index = 0; index < text.length; index++) {
    final unit = text.codeUnitAt(index);
    final letter =
        (unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a) ||
        unit == 0x5f ||
        (colon && unit == 0x3a);
    final digit = unit >= 0x30 && unit <= 0x39;
    if (!letter && (index == 0 || !digit)) return false;
  }
  return true;
}

/// Whether [a] and [b] hold the same elements in the same order.
bool _sameList<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

/// The log of the metrics, whose lines carry the scope `metrics`.
const _log = Logger('metrics');
