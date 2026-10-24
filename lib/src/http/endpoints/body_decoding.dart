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

/// The body of [request] decoded as a [T], the type of an endpoint.
///
/// - `void` ignores the body and gives null;
/// - an empty body gives null when [T] is nullable, and is refused
///   otherwise;
/// - `String` gives the text as it is;
/// - anything else is decoded as JSON, and kept as it is when it already is
///   a [T], such as a `Map<String, Object?>`, an `int` or a `bool`, an
///   `int` becoming a `double` for a [T] of `double`;
/// - otherwise [T] is a [JsonModel], read by [Models.read].
///
/// The body is read within the bound [Endpoints] set on [request], the
/// [Endpoint.maxBodyBytes] of its endpoint: a `void` endpoint reads none,
/// so a body sent to it costs nothing until the route reads it itself.
///
/// Throws a [Refusal.invalid] for a missing, non-JSON or mismatched body,
/// one that nests too deep or holds an object of too many members
/// ([_checkJsonShape]), or one that is not text in its charset, which
/// answers 400 before the endpoint runs, a [Refusal.tooLarge] for a body
/// over the bound, a 413, and an [UnregisteredModelError] for a type no
/// reader was registered for.
Future<T> _decodeBody<T>(Request request) async {
  if (T == _typeOf<void>()) return null as T;
  final text = await request.body();
  if (text.isEmpty) {
    if (null is T) return null as T;
    throw const Refusal.invalid('Expected a body.');
  }
  if (T == String || T == _typeOf<String?>()) return text as T;
  _checkJsonShape(text);
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const Refusal.invalid('Expected a JSON body.');
  }
  return _fromJson<T>(json);
}

/// [json], a decoded JSON value, as a [T]: kept as it is when it already
/// is a [T], an `int` becoming a `double` for a [T] of `double`, and read
/// by [Models.read] when [T] is a [JsonModel].
///
/// Throws a [Refusal.invalid] for a value of another shape, and an
/// [UnregisteredModelError] for a type no reader was registered for.
T _fromJson<T>(Object? json) {
  if (json is T) return json;
  if (json is int && <double>[] is List<T>) return json.toDouble() as T;
  if (Models.has<T>()) {
    try {
      return Models.read<T>(json);
    } on FormatException catch (error) {
      throw Refusal.invalid(error.message);
    }
  }
  if (_isPlainJson<T>()) {
    throw Refusal.invalid('Expected a value of type $T.');
  }
  throw UnregisteredModelError(T);
}

/// Whether [T] is a type JSON decodes to by itself, which a body of
/// another shape does not match.
bool _isPlainJson<T>() {
  return <T>[] is List<num?> ||
      <T>[] is List<bool?> ||
      <T>[] is List<String?> ||
      <T>[] is List<Map<String, Object?>?> ||
      <T>[] is List<List<Object?>?>;
}

/// The type [X], to compare a type parameter with `void`, which has no
/// literal.
Type _typeOf<X>() => X;
