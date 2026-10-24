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

/// The values of a project that cross the wire as JSON, and the registry
/// that reads them back by their type.
library;

/// A value of the project that is written as JSON and read back from it:
/// the body a route receives, the value it returns, an event it publishes.
///
/// A model writes itself with [toJson], and declares a constructor
/// `fromJson(Map<String, Object?> json)` that reads it back. Dart cannot
/// require a constructor of a subclass, so `scribe_cli` checks it: it finds
/// every class of `lib/` that extends [JsonModel], reports one without
/// `fromJson`, and the generated server registers the others in [Models]
/// when it starts. A route then receives a model as its body without the
/// project writing a line of registration.
///
/// JSON fields are written in snake case, as on the wire.
///
/// ```dart
/// final class User extends JsonModel {
///   const User({required this.name});
///
///   factory User.fromJson(Map<String, Object?> json) =>
///       User(name: json['name']! as String);
///
///   final String name;
///
///   @override
///   Map<String, Object?> toJson() => {'name': name};
/// }
///
/// class UserAdd extends Post<User> {
///   @override
///   Future<Result> call(RequestContext<User> context) async =>
///       Ok(context.body, status: 201);
/// }
/// ```
// ignore: one_member_abstracts
abstract class JsonModel {
  /// A model, for the subclasses.
  ///
  /// [JsonModel] has one member and stays a class rather than a function type,
  /// since the bound `T extends JsonModel` is what the registry relies on.
  const JsonModel();

  /// This model as JSON, with its fields in snake case.
  Map<String, Object?> toJson();
}

/// The registry that reads a [JsonModel] back from JSON by its type.
///
/// Dart has no static member a subclass must write, so `T.fromJson` does
/// not compile for a type parameter `T`; the registry keeps, for each
/// type, the function that reads it. The generated server fills it with
/// every model of `lib/` before the first request, so a project never
/// calls [register] itself unless it builds a server by hand.
///
/// ```dart
/// Models.register<User>(User.fromJson);
/// Models.read<User>({'name': 'Ana'}).name; // Ana
/// ```
abstract final class Models {
  /// The readers, one per registered type.
  static final _readers = <_Reader<JsonModel>>[];

  /// The reader found for each type parameter already read, `User` and
  /// `User?` apart, emptied by [register].
  ///
  /// Finding a reader tests each registered type, two list allocations a
  /// test, which costs about 2 µs per body for the last of fifty models; a
  /// lookup by type costs a few tens of nanoseconds.
  static final _byType = <Type, _Reader<JsonModel>>{};

  /// Registers [fromJson] as the way to read a [T], replacing a reader
  /// registered before for the same type, as a hot reload does.
  static void register<T extends JsonModel>(
    T Function(Map<String, Object?> json) fromJson,
  ) {
    _byType.clear();
    _readers
      ..removeWhere((reader) => reader.reads<T>())
      ..add(_Reader<T>(fromJson));
  }

  /// Whether a reader is registered for [T], nullable or not.
  ///
  /// The answer is found as [read] finds its reader, kept by type, so a
  /// route that asks it on every body pays the search once.
  static bool has<T>() => _readerOrNull<T>() != null;

  /// The [T] that [json] holds.
  ///
  /// [T] may be nullable, `User?`, and reads like `User`. Throws an
  /// [UnregisteredModelError] when no reader was registered for [T], and a
  /// [FormatException] when [json] is not an object or does not hold a
  /// [T], whatever its reader throws.
  static T read<T>(Object? json) => _readerOf<T>().read(json) as T;

  /// The reader of [T], from [_byType] or found among [_readers] and kept.
  ///
  /// Throws an [UnregisteredModelError] when no reader reads [T].
  static _Reader<JsonModel> _readerOf<T>() =>
      _readerOrNull<T>() ?? (throw UnregisteredModelError(T));

  /// The reader of [T], from [_byType] or found among [_readers] and kept,
  /// or null when none reads it.
  static _Reader<JsonModel>? _readerOrNull<T>() {
    if (_byType[T] case final reader?) return reader;
    for (final reader in _readers) {
      if (reader.reads<T>()) return _byType[T] = reader;
    }
    return null;
  }
}

/// The refusal a `fromJson` throws for a JSON it cannot read on this
/// instance yet, but will read later, which `Models.read` lets through as
/// it is rather than as a [FormatException].
///
/// A job sealed under a key that a newer instance added is the case: the
/// queue tries it again later instead of burying it as unreadable, which
/// it would do for a [FormatException]. `UnknownSealKey`, the refusal of
/// the job seal, implements it.
///
/// ```dart
/// final class KeyNotHeld implements NotReadableYet {}
/// ```
abstract interface class NotReadableYet implements Exception {}

/// The reader of one model type [M].
final class _Reader<M extends JsonModel> {
  /// The reader that calls [_fromJson].
  const _Reader(this._fromJson);

  /// The constructor that reads an [M].
  final M Function(Map<String, Object?> json) _fromJson;

  /// Whether [T] is [M] or `M?`.
  bool reads<T>() {
    if (null is T) return <M?>[] is List<T> && <T>[] is List<M?>;
    return <M>[] is List<T> && <T>[] is List<M>;
  }

  /// The [M] that [json] holds.
  ///
  /// Throws a [FormatException] when [json] is not an object, or when
  /// [_fromJson] throws on it: a body that misses a field or gives it the
  /// wrong type is a mistake of the client, not of the server.
  ///
  /// The message of a [FormatException] that [_fromJson] throws is kept,
  /// since the model wrote it for the client; any other error, such as a
  /// failed cast, gives a sentence that names only [M], so the reply does
  /// not show the client how the server is written. A [NotReadableYet]
  /// goes through as it is, for the caller that tries again later.
  M read(Object? json) {
    if (json is! Map<String, Object?>) {
      throw FormatException('Expected a JSON object for $M.');
    }
    try {
      return _fromJson(json);
    } on NotReadableYet {
      rethrow;
    } on FormatException catch (error) {
      throw FormatException(error.message);
    } on Object {
      throw FormatException('The JSON object is not a valid $M.');
    }
  }
}

/// The error of reading a model type that was never registered.
///
/// The generated server registers every model of `lib/`, so this means a
/// model lives elsewhere, or a server was built by hand without
/// [Models.register].
final class UnregisteredModelError extends Error {
  /// The error for [type].
  UnregisteredModelError(this.type);

  /// The type that has no reader.
  final Type type;

  @override
  String toString() =>
      'UnregisteredModelError: no reader for $type. Declare $type in lib/ '
      'with a fromJson constructor, or call Models.register<$type>.';
}
