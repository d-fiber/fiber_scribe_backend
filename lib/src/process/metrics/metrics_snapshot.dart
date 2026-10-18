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
  /// ```dart
  /// snapshot.render();
  /// // # HELP scribe_http_requests_total Requests answered.
  /// // # TYPE scribe_http_requests_total counter
  /// // scribe_http_requests_total{method="GET",route="/",status="2xx"} 3
  /// ```
  String render() {
    final text = StringBuffer();
    for (final family in families) {
      family._render(text);
    }
    return (text..write(appended)).toString();
  }
}

/// One metric of a [MetricsSnapshot]: its name, its help, its kind, the
/// bounds of its buckets and the numbers of each series.
final class MetricFamily {
  /// The metric [name] of [kind], described by [help], whose series are
  /// [series], with the upper bounds [bounds] when it is a histogram.
  MetricFamily({
    required this.name,
    required this.help,
    required this.kind,
    required this.bounds,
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

  /// The numbers of each series, by the text of its labels as
  /// [labelText] writes it.
  ///
  /// A counter or a gauge holds its value; a histogram holds its count per
  /// bucket, not cumulative, then the count past the last bound, the sum
  /// and the number of its observations.
  final Map<String, List<double>> series;

  /// A copy of this family whose numbers [_add] may change.
  MetricFamily _copy() => MetricFamily(
    name: name,
    help: help,
    kind: kind,
    bounds: bounds,
    series: {
      for (final MapEntry(:key, :value) in series.entries) key: List.of(value),
    },
  );

  /// Adds the numbers of [other], a family of the same metric, to those of
  /// this one.
  void _add(MetricFamily other) {
    for (final MapEntry(:key, :value) in other.series.entries) {
      final numbers = series[key];
      if (numbers == null) {
        series[key] = List.of(value);
        continue;
      }
      for (var index = 0; index < numbers.length; index++) {
        numbers[index] += value[index];
      }
    }
  }

  /// Writes this metric to [text] in the text format of Prometheus.
  void _render(StringBuffer text) {
    text
      ..write('# HELP $name ${_escapeHelp(help)}\n')
      ..write('# TYPE $name ${kind.name}\n');
    for (final MapEntry(:key, :value) in series.entries) {
      if (kind != MetricKind.histogram) {
        text.write('$name$key ${_number(value[0])}\n');
        continue;
      }
      var cumulative = 0.0;
      for (var index = 0; index <= bounds.length; index++) {
        cumulative += value[index];
        final bound = index < bounds.length ? _number(bounds[index]) : '+Inf';
        text.write(
          '${name}_bucket${_withLabel(key, 'le', bound)} '
          '${_number(cumulative)}\n',
        );
      }
      text
        ..write('${name}_sum$key ${_number(value[bounds.length + 1])}\n')
        ..write('${name}_count$key ${_number(value[bounds.length + 2])}\n');
    }
  }
}

/// The labels [names] with the values [values], written as the text format
/// of Prometheus writes them after a metric name, or the empty string with
/// no label.
///
/// A value has its backslashes, double quotes and line breaks escaped, so
/// a value that holds one cannot end the line or forge another label.
///
/// ```dart
/// labelText(['route'], ['/a"b']); // {route="/a\"b"}
/// ```
String labelText(List<String> names, List<String> values) {
  if (names.isEmpty) return '';
  final text = StringBuffer('{');
  for (var index = 0; index < names.length; index++) {
    if (index > 0) text.write(',');
    text
      ..write(names[index])
      ..write('="')
      ..write(_escapeValue(values[index]))
      ..write('"');
  }
  text.write('}');
  return text.toString();
}

/// [labels], the text of the labels of a series, with [name] set to
/// [value] after them.
String _withLabel(String labels, String name, String value) => labels.isEmpty
    ? '{$name="$value"}'
    : '${labels.substring(0, labels.length - 1)},$name="$value"}';

/// [value] as the text format writes a label value inside its quotes.
///
/// A value with nothing to escape, the case of nearly every call, is
/// returned as it is, without the three copies escaping would make.
String _escapeValue(String value) {
  for (final unit in value.codeUnits) {
    if (unit == 0x5c || unit == 0x22 || unit == 0x0a) {
      return value
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"')
          .replaceAll('\n', r'\n');
    }
  }
  return value;
}

/// [help] as the text format writes it after `# HELP`.
String _escapeHelp(String help) =>
    help.replaceAll(r'\', r'\\').replaceAll('\n', r'\n');

/// [value] as the text format writes a number: a whole number without its
/// decimal point, `+Inf`, `-Inf` and `NaN` as Prometheus reads them.
String _number(double value) {
  if (value.isNaN) return 'NaN';
  if (value.isInfinite) return value > 0 ? '+Inf' : '-Inf';
  if (value == value.truncateToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  return value.toString();
}
