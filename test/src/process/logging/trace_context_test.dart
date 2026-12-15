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

import 'package:fiber_scribe_backend/process.dart';
import 'package:test/test.dart';

void main() {
  const traceId = '4bf92f3577b34da6a3ce929d0e0e4736';
  const parent = '00-$traceId-00f067aa0ba902b7-01';

  test('continues a valid traceparent under a span of its own', () {
    final trace = TraceContext.continuing(parent, 'a=1,b=2')!;

    expect(trace.traceId, traceId);
    expect(trace.spanId, matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(trace.spanId, isNot('00f067aa0ba902b7'));
    expect(trace.traceparent, '00-$traceId-${trace.spanId}-01');
    expect(trace.tracestate, 'a=1,b=2');
  });

  test('keeps only the sampled flag', () {
    final unsampled = TraceContext.continuing(
      '00-$traceId-00f067aa0ba902b7-fe',
      null,
    )!;
    final sampled = TraceContext.continuing(
      '00-$traceId-00f067aa0ba902b7-03',
      null,
    )!;

    expect(unsampled.traceparent, endsWith('-00'));
    expect(sampled.traceparent, endsWith('-01'));
  });

  test('refuses a traceparent the W3C Trace Context does not accept', () {
    for (final header in [
      '',
      'ff-$traceId-00f067aa0ba902b7-01',
      '00-${'0' * 32}-00f067aa0ba902b7-01',
      '00-$traceId-${'0' * 16}-01',
      '00-${traceId.toUpperCase()}-00f067aa0ba902b7-01',
      '00-$traceId-00f067aa0ba902b7-01-extra',
      '00_$traceId-00f067aa0ba902b7-01',
      '00-$traceId-00f067aa0ba902b7-0g',
      '$parent,$parent',
    ]) {
      expect(TraceContext.continuing(header, null), isNull, reason: header);
    }
  });

  test('reads a later version for its first fields only', () {
    final later = TraceContext.continuing(
      '01-$traceId-00f067aa0ba902b7-01-more',
      null,
    );
    final glued = TraceContext.continuing(
      '01-$traceId-00f067aa0ba902b7-01more',
      null,
    );

    expect(later?.traceId, traceId);
    expect(glued, isNull);
  });

  test('drops a tracestate too long or with a control character', () {
    final longest = TraceContext.continuing(parent, 'a=${'x' * 510}')!;
    final tooLong = TraceContext.continuing(parent, 'a=${'x' * 511}')!;
    final broken = TraceContext.continuing(parent, 'a=1\nb=2')!;

    expect(longest.tracestate, hasLength(512));
    expect(tooLong.tracestate, isNull);
    expect(broken.tracestate, isNull);
  });

  test('starts a new unsampled trace with random identifiers', () {
    final first = TraceContext.start();
    final second = TraceContext.start();

    expect(
      first.traceparent,
      matches(RegExp(r'^00-[0-9a-f]{32}-[0-9a-f]{16}-00$')),
    );
    expect(first.traceId, isNot(second.traceId));
    expect(first.tracestate, isNull);
  });

  test('is current only inside run', () {
    final trace = TraceContext.start();

    expect(TraceContext.run(trace, () => TraceContext.current), same(trace));
    expect(TraceContext.current, isNull);
  });
}
