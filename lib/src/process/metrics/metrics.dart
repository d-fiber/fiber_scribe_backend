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
import 'package:meta/meta.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The metrics of this process: counters, gauges and histograms, by name,
/// written in the text format Prometheus reads.
///
/// A server that serves hundreds of thousands of users is watched by
/// numbers, not by reading its log: how many requests each route answers,
/// how long they take, how many fail. Every hosting target reads the text
/// format of Prometheus, Google Managed Prometheus, Amazon Managed
/// Prometheus and a Prometheus of one's own alike, so a project that moves
/// keeps its dashboards. The numbers and the page are kept by the kit of
/// `scribe/core`.
///
/// A metric is declared once, by [counter], [gauge] or [histogram], with
/// the names of its labels, and each call that records gives the values of
/// those labels, in the same order. Every distinct set of values is a
/// series kept for the life of the process, so a label takes values from a
/// small set, such as a route template or a status class, never a raw
/// path, an identifier or an address. A metric holds at most [maxSeries]
/// series; past that, a new set of values is counted in the series whose
/// every label is `other`, so a label fed by mistake from user input costs
/// memory once and never again.
///
/// Every isolate of a production server counts into the same metrics, so
/// a scrape reads the whole process at once.
///
/// ```dart
/// final sent = Metrics.counter(
///   'app_emails_sent_total',
///   help: 'Emails handed to the mail provider.',
///   labels: ['template'],
/// );
/// sent.add(['welcome']);
/// Metrics.render();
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

  /// The text written after the metrics of the process, such as those of
  /// the engine that serves it, or null for none.
  @internal
  static String Function()? appended;

  /// The metrics this isolate reached, by the handle of the kit, so that a
  /// second declaration gives the same object.
  static final Map<int, Metric> _metrics = {};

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
  }) => _declare(
    name,
    help: help,
    labels: labels,
    kind: PrometheusKind.counter,
    create: (handle) => Counter._(handle, name, help, labels),
  );

  /// The gauge [name], declared with [help] and [labels] on its first
  /// call, and the same gauge on the next.
  ///
  /// A gauge goes up and down, such as the number of requests in flight.
  /// Every isolate of the process sets and moves the same value.
  ///
  /// Throws what [counter] throws.
  static Gauge gauge(
    String name, {
    required String help,
    List<String> labels = const [],
  }) => _declare(
    name,
    help: help,
    labels: labels,
    kind: PrometheusKind.gauge,
    create: (handle) => Gauge._(handle, name, help, labels),
  );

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
  }) => _declare(
    name,
    help: help,
    labels: labels,
    kind: PrometheusKind.histogram,
    bounds: buckets,
    create: (handle) => Histogram._(handle, name, help, labels),
  );

  /// The page of every metric of the process in the text format of
  /// Prometheus, then the [appended] text.
  static String render() {
    final page = processMetricsPage();
    final source = appended;
    if (source == null) return page;
    try {
      return page + source();
      // ignore: avoid_catching_errors
    } on StateError {
      return page;
    }
  }

  /// Forgets every metric of the process, for a test that starts from
  /// none.
  @visibleForTesting
  static void reset() {
    resetProcessMetrics();
    _metrics.clear();
  }

  /// The metric the kit declares for [name], made by [create] the first
  /// time this isolate reaches it.
  static M _declare<M extends Metric>(
    String name, {
    required String help,
    required List<String> labels,
    required PrometheusKind kind,
    required M Function(int handle) create,
    List<double> bounds = const [],
  }) {
    final int handle;
    try {
      handle = declareProcessMetric(
        name: name,
        help: help,
        kind: kind,
        labels: labels,
        bounds: bounds,
      );
    } on MetricRefusal catch (refusal) {
      final value = switch (refusal.argument) {
        'name' => name,
        'labels' => refusal.label,
        _ => bounds,
      };
      throw ArgumentError.value(value, refusal.argument, refusal.message);
    }
    return _metrics.putIfAbsent(handle, () => create(handle)) as M;
  }
}

/// A metric of [Metrics]: its name, its help and its label names.
sealed class Metric {
  /// The metric the kit numbers [_handle], named [name], described by
  /// [help], whose series are told apart by the label names [labels].
  Metric(this._handle, this.name, this.help, List<String> labels)
    : labels = List.unmodifiable(labels);

  /// The name of this metric, such as `scribe_http_requests_total`.
  final String name;

  /// The sentence the exposition writes after `# HELP`.
  final String help;

  /// The names of the labels of this metric, in the order each call gives
  /// their values.
  final List<String> labels;

  /// The number of this metric in the kit.
  final int _handle;

  /// Throws or warns for what recording [amount] in the series of
  /// [values] did.
  void _recorded(MetricRecorded done, List<String> values, num amount) {
    switch (done) {
      case MetricRecorded.counted || MetricRecorded.gone:
        return;
      case MetricRecorded.overflowed:
        _log.warning(
          'metric holds its most series, others are counted under other',
          fields: {'metric': name, 'series': Metrics.maxSeries},
        );
      case MetricRecorded.wrongValues:
        throw ArgumentError.value(
          values,
          'labels',
          'gives ${values.length} values for ${labels.length} labels',
        );
      case MetricRecorded.negative:
        throw ArgumentError.value(amount, 'amount', 'must be 0 or more');
    }
  }
}

/// A count that only goes up, such as the number of requests answered.
///
/// ```dart
/// Metrics.counter('app_signups_total', help: 'Accounts created.').add();
/// ```
final class Counter extends Metric {
  /// The counter [name], with [help] and [labels].
  Counter._(super._handle, super.name, super.help, super.labels);

  /// Adds [amount], one by default, to the series of [values].
  ///
  /// Throws an [ArgumentError] when [amount] is negative, since a counter
  /// that goes down reads as a restart of the server.
  void add([List<String> values = const [], num amount = 1]) => _recorded(
    addToProcessMetric(_handle, values: values, amount: amount.toDouble()),
    values,
    amount,
  );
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
  Gauge._(super._handle, super.name, super.help, super.labels);

  /// Sets the series of [values] to [value].
  void set(num value, [List<String> values = const []]) => _recorded(
    setProcessMetric(_handle, values: values, value: value.toDouble()),
    values,
    value,
  );

  /// Adds [delta], which may be negative, to the series of [values].
  void add(num delta, [List<String> values = const []]) => _recorded(
    addToProcessMetric(_handle, values: values, amount: delta.toDouble()),
    values,
    delta,
  );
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
  /// The histogram [name], with [help] and [labels].
  Histogram._(
    super._handle,
    super.name,
    super.help,
    super.labels,
  );

  /// Counts [value] in its bucket of the series of [values], and in the
  /// sum and the number of that series.
  void observe(num value, [List<String> values = const []]) => _recorded(
    observeProcessMetric(_handle, values: values, value: value.toDouble()),
    values,
    value,
  );
}

/// The log of the metrics.
const _log = Logger('metrics');
