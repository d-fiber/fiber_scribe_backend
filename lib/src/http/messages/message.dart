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

/// The bytes of [stream] gathered in one list, refused with a
/// [Refusal.tooLarge] as soon as they pass [maxBytes], or with a
/// [Refusal.invalid] when the last one has not come [timeout] after the
/// reading started.
///
/// It is [_within] for a reader that wants the whole body, the common case
/// of a JSON or a text body, written on the subscription itself: going
/// through the stream of [_within] costs about four microseconds more per
/// request. A refusal stops the reading of [stream].
///
/// ```dart
/// await _gathered(Stream.value([1, 2, 3]), 2, timeout); // throws a 413
/// ```
Future<List<int>> _gathered(
  Stream<List<int>> stream,
  int maxBytes,
  Duration timeout,
) {
  final bytes = BytesBuilder(copy: false);
  final gathered = Completer<List<int>>();
  late final StreamSubscription<List<int>> subscription;
  void refuse(Object error, [StackTrace? stackTrace]) {
    if (gathered.isCompleted) return;
    unawaited(subscription.cancel());
    gathered.completeError(error, stackTrace);
  }

  final deadline = Timer(timeout, () => refuse(_late()));
  subscription = stream.listen(
    (chunk) {
      if (bytes.length + chunk.length > maxBytes) {
        deadline.cancel();
        refuse(_tooLarge(maxBytes));
      } else {
        bytes.add(chunk);
      }
    },
    onError: (Object error, StackTrace stackTrace) {
      deadline.cancel();
      refuse(error, stackTrace);
    },
    onDone: () {
      deadline.cancel();
      if (!gathered.isCompleted) gathered.complete(bytes.takeBytes());
    },
    cancelOnError: true,
  );
  return gathered.future;
}

/// The bytes of [stream] gathered in one list, for a body the engine
/// bounds as it arrives: its failures, a [Refusal] past a bound, pass as
/// they are.
Future<List<int>> _collected(Stream<List<int>> stream) async {
  final bytes = BytesBuilder(copy: false);
  await stream.forEach(bytes.add);
  return bytes.takeBytes();
}

/// The refusal of a body over [maxBytes], a 413.
Refusal _tooLarge(int maxBytes) => Refusal.tooLarge('The body is over $maxBytes bytes.');

/// The refusal of a body that did not arrive before its deadline, a 400.
Refusal _late() => const Refusal.invalid('The body did not arrive in time.');

/// The chunks of [stream] as they arrive, ended with a [Refusal.tooLarge]
/// as soon as the bytes so far pass [maxBytes], or with a
/// [Refusal.invalid] when the last byte has not come [timeout] after the
/// reading started.
///
/// The refusal comes before the chunk that passes the bound is handed on,
/// and stops the reading of [stream], so a reader never holds more than
/// [maxBytes] of it. The deadline stops a client that sends its body a
/// byte at a time, which would otherwise hold a request, its memory and
/// its connection for as long as it likes; it covers the whole read,
/// including the time a reader that streams the body pauses it. A reader
/// that cancels stops the deadline too. A reader that gathers the whole
/// body goes through [_gathered] instead.
///
/// ```dart
/// await _within(Stream.value([1, 2, 3]), 2, timeout).drain<void>(); // a 413
/// ```
Stream<List<int>> _within(
  Stream<List<int>> stream,
  int maxBytes,
  Duration timeout,
) {
  late final StreamSubscription<List<int>> upstream;
  late final Timer deadline;
  var read = 0;
  final controller = StreamController<List<int>>(sync: true);
  void refuse(Refusal refusal) {
    deadline.cancel();
    unawaited(upstream.cancel());
    controller
      ..addError(refusal)
      ..close();
  }

  controller
    ..onListen = () {
      deadline = Timer(timeout, () => refuse(_late()));
      upstream = stream.listen(
        (chunk) {
          read += chunk.length;
          if (read > maxBytes) {
            refuse(_tooLarge(maxBytes));
          } else {
            controller.add(chunk);
          }
        },
        onError: controller.addError,
        onDone: () {
          deadline.cancel();
          unawaited(controller.close());
        },
      );
    }
    ..onPause = (() => upstream.pause())
    ..onResume = (() => upstream.resume())
    ..onCancel = () {
      deadline.cancel();
      return upstream.cancel();
    };
  return controller.stream;
}

/// [bytes] decoded with the charset the `Content-Type` of [headers] names,
/// UTF-8 when it names none or cannot be read.
///
/// A header a client wrote wrongly is the client's mistake, not a failure
/// of the server, so it falls back to UTF-8 rather than throw; bytes that
/// are not text in the chosen charset are a [Refusal.invalid], a 400. A
/// content type without parameters, such as `application/json`, names no
/// charset, and is not parsed.
String _bodyText(List<int> bytes, Map<String, String> headers) {
  var encoding = utf8 as Encoding;
  final type = headers['content-type'];
  if (type != null && type.contains(';')) {
    try {
      final charset = MediaType.parse(type).parameters['charset'];
      encoding = (charset == null ? null : Encoding.getByName(charset)) ?? utf8;
    } on FormatException {
      encoding = utf8;
    }
  }
  try {
    return encoding.decode(bytes);
  } on FormatException {
    throw const Refusal.invalid('The body is not valid text in its charset.');
  }
}

/// The body of an HTTP message, which a [Request] and a [Response] read the
/// same way.
///
/// A body is a stream that can be listened to once, yet a middleware
/// often reads the body before the handler does, or after it to log it.
/// [body] therefore reads the text once and keeps it, so every later call,
/// from any middleware, returns the same text, and an error while reading
/// is returned by every call.
mixin _MessageBody {
  /// The body of this message, as its bytes arrive.
  Stream<List<int>> _readBody();

  /// The body of this message, read whole as text.
  Future<String> _readBodyText();

  /// The text an earlier [body] kept, or null before the first.
  Completer<String>? get _kept;

  /// Keeps [body] as the text of this message, for every later [body].
  void _keepBody(Completer<String> body);

  /// The headers of this message, with case-insensitive names.
  Map<String, String> get headers;

  /// The body of this message, as its bytes arrive.
  ///
  /// The stream can be listened to once, and not after [body] read the
  /// body: a handler that needs both reads [body] alone.
  Stream<List<int>> bytes() => _readBody();

  /// The body of this message as text, decoded with the charset of its
  /// content type, UTF-8 when it names none.
  ///
  /// The text is read once and kept, so a middleware that reads the body
  /// leaves it readable for the next one, and later calls return the same
  /// text. An error while reading is returned by every call.
  Future<String> body() => _keptBody(_readBodyText);

  /// The text kept by an earlier read of this body, or the text [read]
  /// gives, kept for every later one, an error included.
  ///
  /// The text is kept before [read] starts, so a second call made while the
  /// first still reads waits for the same text instead of reading a stream
  /// already listened to.
  Future<String> _keptBody(Future<String> Function() read) {
    final kept = _kept;
    if (kept != null) return kept.future;
    final completer = Completer<String>();
    _keepBody(completer);
    Future.sync(read).then(
      completer.complete,
      onError: completer.completeError,
    );
    return completer.future;
  }

  /// The body of this message parsed as a form, URL-encoded or multipart.
  ///
  /// Throws a [StateError] when the content type is neither
  /// `application/x-www-form-urlencoded` nor `multipart/form-data`.
  Future<FormData> formData() {
    return parseFormData(headers: headers, body: body, bytes: bytes);
  }

  /// The body of this message decoded as JSON: a map, a list, a string, a
  /// number, a boolean or null.
  ///
  /// The value is `dynamic`, so a route that indexes the result directly,
  /// `(await request.json())['name']`, compiles without a cast. Throws a [FormatException] when the body is not
  /// JSON, an empty body included.
  Future<dynamic> json() async => jsonDecode(await body());
}
