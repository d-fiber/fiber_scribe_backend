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

part of '../runtime.dart';

/// The headers of a message as scribe holds them: each name, whatever its
/// case, with every value it was given, in order.
///
/// A request and a response read their headers by a name whose case does
/// not matter, and most readers want one value; a repeated header, such as
/// `Set-Cookie`, still keeps each of its values apart for the server that
/// writes them. [single] joins the values of each name with commas, built
/// once on first read, and the map itself keeps them all. It cannot be
/// modified: a copy of a message takes new headers with
/// [_changedHeaders].
///
/// ```dart
/// final headers = _Headers.of({'X-Id': ['1', '2']});
/// headers['x-id']; // [1, 2]
/// headers.single['X-ID']; // 1,2
/// ```
final class _Headers extends UnmodifiableMapView<String, List<String>> {
  /// The headers of [values], those without a value left out.
  _Headers._(Iterable<MapEntry<String, List<String>>> values)
    : super(
        CaseInsensitiveMap.fromEntries(
          values
              .where((entry) => entry.value.isNotEmpty)
              .map(
                (entry) => MapEntry(entry.key, List.unmodifiable(entry.value)),
              ),
        ),
      );

  /// No header at all, shared by every message without one.
  _Headers._empty() : super(const {});

  /// [values] as headers: the same instance when they already are, so a
  /// copy that changes no header builds nothing.
  factory _Headers.of(Map<String, List<String>>? values) {
    if (values == null || values.isEmpty) return _none;
    if (values is _Headers) return values;
    return _Headers._(values.entries);
  }

  /// The headers of a message with none.
  static final _none = _Headers._empty();

  /// The headers of an empty message that announced no length: a
  /// `Content-Length` of zero.
  static final _zeroLength = _Headers._([
    const MapEntry('content-length', ['0']),
  ]);

  /// The value of each header, its values joined by commas, by a name
  /// whose case does not matter.
  late final Map<String, String> single = UnmodifiableMapView(
    CaseInsensitiveMap.from(
      map((name, values) => MapEntry(name, _joinedValues(values))),
    ),
  );
}

/// [values] joined as one header value: by commas, the form HTTP gives a
/// repeated header.
String _joinedValues(List<String> values) =>
    values.length == 1 ? values.single : values.join(',');

/// The headers a constructor of a message was given, each value a [String]
/// or a list of them, as lists, or null when there are none.
///
/// Throws an [ArgumentError] for a value of another type.
Map<String, List<String>>? _expandedHeaders(Map<String, Object>? headers) {
  if (headers is Map<String, List<String>>) return headers;
  if (headers == null || headers.isEmpty) return null;
  return {
    for (final MapEntry(key: name, :value) in headers.entries)
      name: _headerValues(value),
  };
}

/// [current] with [changes] applied: a value replaces the header of its
/// name, whatever the case, and null removes it.
///
/// ```dart
/// _changedHeaders(_Headers.of({'a': ['1']}), {'A': null, 'b': '2'});
/// // {b: [2]}
/// ```
Map<String, List<String>> _changedHeaders(
  Map<String, List<String>> current,
  Map<String, Object?>? changes,
) {
  if (changes == null || changes.isEmpty) return current;
  final changed = CaseInsensitiveMap<List<String>>.from(current);
  for (final MapEntry(key: name, :value) in changes.entries) {
    if (value == null) {
      changed.remove(name);
    } else {
      changed[name] = _headerValues(value);
    }
  }
  return changed;
}

/// The values of one header given as a [String] or a list of strings.
List<String> _headerValues(Object value) => switch (value) {
  final String text => [text],
  final List<String> values => values,
  _ => throw ArgumentError('Expected String or List<String>, got: `$value`.'),
};

/// [headers] completed with what [body] tells of itself: its length, and
/// the charset of a text it encoded.
///
/// A body whose length is known before it is read, a text or bytes,
/// announces it in `Content-Length`, unless the headers already give the
/// same, set an explicit length for an empty body, or name a
/// `Transfer-Encoding` other than `identity`. A text that had to be encoded
/// in UTF-8 because it is not plain ASCII, or in another charset given with
/// it, names that charset in its `Content-Type`, `application/octet-stream`
/// when there was none. A stream, whose length is not known, adds nothing:
/// the server frames it. These are the rules shelf applies to its messages,
/// kept so that a message reads the same headers once scribe holds it.
///
/// ```dart
/// _framed(null, _Body('hi')); // {content-length: [2]}
/// _framed(null, _Body(Stream.value([1]))); // {}
/// ```
_Headers _framed(Map<String, List<String>>? headers, _Body body) {
  final length = body.contentLength;
  final sameEncoding = _namesEncodingOf(headers, body);
  if (sameEncoding) {
    if (length == null || _findHeader(headers, 'content-length') == '$length') {
      return _Headers.of(headers);
    }
    if (length == 0 && (headers == null || headers.isEmpty)) {
      return _Headers._zeroLength;
    }
  }
  final framed = headers == null
      ? CaseInsensitiveMap<List<String>>()
      : CaseInsensitiveMap<List<String>>.from(headers);
  if (!sameEncoding) {
    final charset = body.encoding!.name;
    final type = framed['content-type'];
    framed['content-type'] = [
      if (type == null)
        'application/octet-stream; charset=$charset'
      else
        MediaType.parse(
          _joinedValues(type),
        ).change(parameters: {'charset': charset}).toString(),
    ];
  }
  final explicitZero =
      length == 0 && _findHeader(headers, 'content-length') != null;
  if (length != null && !explicitZero) {
    final coding = framed['transfer-encoding'];
    if (coding == null || _joinedValues(coding).toLowerCase() == 'identity') {
      framed['content-length'] = ['$length'];
    }
  }
  return _Headers.of(framed);
}

/// Whether the `Content-Type` of [headers] already names the charset
/// [body] was encoded with, or [body] was encoded with none.
bool _namesEncodingOf(Map<String, List<String>>? headers, _Body body) {
  final encoding = body.encoding;
  if (encoding == null) return true;
  final type = _findHeader(headers, 'content-type');
  if (type == null) return false;
  final charset = MediaType.parse(type).parameters['charset'];
  return Encoding.getByName(charset) == encoding;
}

/// The value of the header [name] in [headers], whatever the case of its
/// name, its values joined by commas, or null when there is none.
String? _findHeader(Map<String, List<String>>? headers, String name) {
  if (headers == null) return null;
  if (headers is _Headers || headers is CaseInsensitiveMap) {
    final values = headers[name];
    return values == null ? null : _joinedValues(values);
  }
  final wanted = name.toLowerCase();
  for (final MapEntry(key: key, :value) in headers.entries) {
    if (key.toLowerCase() == wanted) return _joinedValues(value);
  }
  return null;
}

/// The charset the `Content-Type` of [headers] names, or null when it names
/// none or one Dart does not know.
///
/// Throws a [FormatException] when the content type cannot be parsed.
Encoding? _charsetOf(Map<String, String> headers) {
  final type = headers['content-type'];
  if (type == null) return null;
  final charset = MediaType.parse(type).parameters['charset'];
  return charset == null ? null : Encoding.getByName(charset);
}
