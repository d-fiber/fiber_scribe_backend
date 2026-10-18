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
import 'dart:math';

import 'package:meta/meta.dart';

/// The W3C trace a request belongs to, and the span this server opens in
/// it, reachable without passing it on.
///
/// A request crosses a load balancer, this server and the services it
/// calls, and each writes its own log. The trace identifier of the
/// `traceparent` header, written on every log line of the request, is
/// what joins them in Cloud Trace, X-Ray or any reader of the W3C Trace
/// Context: without it, the lines of one request are found server by
/// server, by time.
///
/// `requestScope()` continues the trace of the incoming `traceparent` when
/// the request comes through the proxies `TRUSTED_PROXY_HOPS` declares,
/// and starts a new one otherwise; either way this server gets a span of
/// its own. The `Logger` of scribe writes [traceId] and [spanId] on every
/// line of the request, and code that calls another service sends
/// [traceparent], with [tracestate] when there is one, so that the trace
/// goes on there. Outside a request [current] is null.
///
/// ```dart
/// final trace = TraceContext.current;
/// final headers = {
///   if (trace != null) 'traceparent': trace.traceparent,
///   if (trace?.tracestate case final state?) 'tracestate': state,
/// };
/// ```
final class TraceContext {
  /// The span [spanId] of the trace [traceId], with the flags [_flags] and
  /// the vendor state [tracestate].
  TraceContext._(this.traceId, this.spanId, this._flags, this.tracestate);

  /// A new trace, with a new span of this server, not sampled.
  ///
  /// ```dart
  /// TraceContext.start().traceparent; // 00-<32 hex>-<16 hex>-00
  /// ```
  @internal
  factory TraceContext.start() =>
      TraceContext._(_randomHex(4), _randomHex(2), '00', null);

  /// A new span of this server in the trace [traceparent] names, carrying
  /// [tracestate] on, or null when [traceparent] is not a header the W3C
  /// Trace Context accepts.
  ///
  /// A header of version `00` is exactly 55 characters; a later version is
  /// read for its first 55, as the specification asks, and version `ff`
  /// is refused. The trace and parent identifiers are lower-case
  /// hexadecimal and not all zeros. Only the sampled flag is kept, the one
  /// version `00` defines. [tracestate] is kept when it holds at most
  /// [maxTracestateLength] visible ASCII characters, and dropped otherwise,
  /// since a list cut in the middle would no longer parse.
  ///
  /// ```dart
  /// TraceContext.continuing(
  ///   '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01',
  ///   null,
  /// )?.traceId; // 4bf92f3577b34da6a3ce929d0e0e4736
  /// ```
  @internal
  static TraceContext? continuing(String? traceparent, String? tracestate) {
    if (traceparent == null || traceparent.length < 55) return null;
    final version = traceparent.substring(0, 2);
    if (!_isHex(version) || version == 'ff') return null;
    if (version == '00' ? traceparent.length != 55 : _extended(traceparent)) {
      return null;
    }
    if (traceparent[2] != '-' ||
        traceparent[35] != '-' ||
        traceparent[52] != '-') {
      return null;
    }
    final traceId = traceparent.substring(3, 35);
    final parentId = traceparent.substring(36, 52);
    final flags = traceparent.substring(53, 55);
    if (!_isNonZeroHex(traceId) || !_isNonZeroHex(parentId) || !_isHex(flags)) {
      return null;
    }
    final sampled = int.parse(flags, radix: 16) & 1 == 1;
    return TraceContext._(
      traceId,
      _randomHex(2),
      sampled ? '01' : '00',
      _keptState(tracestate),
    );
  }

  /// The longest `tracestate` carried on, 512 characters, the length the
  /// W3C Trace Context lets a vendor cut a longer one at.
  static const int maxTracestateLength = 512;

  /// The key the trace is stored under in its zone, private so that no one
  /// else can set it.
  static final Object _key = Object();

  /// The source of the identifiers, which only have to be unpredictable
  /// enough not to collide across instances.
  static final Random _random = Random.secure();

  /// The identifier of the trace, 32 lower-case hexadecimal characters,
  /// shared by every server the request crosses.
  final String traceId;

  /// The identifier of the span of this server in the trace, 16 lower-case
  /// hexadecimal characters, new for each request.
  final String spanId;

  /// The flags of the trace, `01` when the caller sampled it, `00`
  /// otherwise.
  final String _flags;

  /// The vendor state of the incoming `tracestate`, null when the request
  /// sent none or one that was not kept.
  final String? tracestate;

  /// The `traceparent` header a call to another service sends, version
  /// `00`, with [spanId] as the parent of what that service does.
  String get traceparent => '00-$traceId-$spanId-$_flags';

  /// The trace of the request being served, or null outside a request.
  static TraceContext? get current => Zone.current[_key] as TraceContext?;

  /// Runs [body] inside [trace], and returns what it returns.
  @internal
  static R run<R>(TraceContext trace, R Function() body) =>
      runZoned(body, zoneValues: {_key: trace});

  /// Whether [traceparent], of a version after `00`, holds more than the
  /// 55 characters it is read for without a dash right after them.
  static bool _extended(String traceparent) =>
      traceparent.length > 55 && traceparent[55] != '-';

  /// [tracestate] when it is short enough and only visible ASCII and
  /// spaces, null otherwise.
  static String? _keptState(String? tracestate) {
    if (tracestate == null ||
        tracestate.isEmpty ||
        tracestate.length > maxTracestateLength) {
      return null;
    }
    for (final unit in tracestate.codeUnits) {
      if (unit < 0x20 || unit > 0x7e) return null;
    }
    return tracestate;
  }

  /// Whether [text] is only lower-case hexadecimal digits.
  static bool _isHex(String text) {
    for (final unit in text.codeUnits) {
      final digit = unit >= 0x30 && unit <= 0x39;
      final letter = unit >= 0x61 && unit <= 0x66;
      if (!digit && !letter) return false;
    }
    return true;
  }

  /// Whether [text] is lower-case hexadecimal with a digit other than zero,
  /// since the W3C Trace Context refuses an identifier of zeros.
  static bool _isNonZeroHex(String text) =>
      _isHex(text) && text.codeUnits.any((unit) => unit != 0x30);

  /// [words] random 32-bit words as lower-case hexadecimal, never all
  /// zeros: 4 for a trace identifier, 2 for a span.
  ///
  /// Each call to [Random.secure] answers up to 32 bits, so a word takes
  /// one call where four separate bytes would take four.
  static String _randomHex(int words) {
    final text = StringBuffer();
    var zero = true;
    for (var index = 0; index < words; index++) {
      final word = _random.nextInt(_wordRange);
      if (word != 0) zero = false;
      text.write(word.toRadixString(16).padLeft(8, '0'));
    }
    return zero ? _randomHex(words) : text.toString();
  }

  /// The number of values a 32-bit word takes.
  static const int _wordRange = 0x100000000;
}
