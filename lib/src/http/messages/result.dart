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

/// What an [Endpoint] answers: a value of type [T], a refusal, or a whole
/// [Response].
///
/// Most routes produce a value or refuse, and the HTTP around it is always
/// the same: a status, a JSON or text body. [Ok] and [Failure] write that
/// HTTP once, here, so a route says what happened rather than how to
/// encode it. A route that needs the HTTP itself, its headers, a stream or
/// a WebSocket upgrade, returns a [Response], which is a result too.
///
/// ```dart
/// return Ok(todo); // 200, the JSON of todo.toJson()
/// return Ok(todo, status: 201);
/// return const Failure(Refusal.missing('No todo numbered 7.'));
/// return Response(body: 'raw', headers: {'x-kind': 'raw'});
/// ```
///
/// A route that writes its type, `Future<Result<Todo>> call(...)`, can
/// only return an [Ok] of a `Todo`, a [Failure] or a [Response], and the
/// generated client reads the type to decode the answer; `Result` without
/// a type stays `Result<Object?>`, whose answer the client leaves as JSON.
sealed class Result<T extends Object?> {
  /// A result, for the subclasses.
  const Result();

  /// The response the server sends for this result.
  Response toResponse();
}

/// A result carrying [value], sent with [status] and [headers].
///
/// A null [value] sends no body, a [String] is sent as text, and anything
/// else as JSON through `jsonEncode`, which calls the `toJson` of an
/// object: a model with a `toJson` is returned as it is.
///
/// ```dart
/// Ok('Welcome!'); // 200 text/plain
/// Ok({'id': 1}); // 200 application/json
/// const Ok(null, status: 204); // 204, no body
/// ```
final class Ok<T> extends Result<T> {
  /// The result of [value], sent with [status] and [headers].
  const Ok(this.value, {this.status = HttpStatus.ok, this.headers = const {}});

  /// What the route produced: null, a string, or a value JSON encodes.
  final T value;

  /// The status of the response, 200 unless the route chose another.
  final int status;

  /// The headers of the response, beside the content type the body sets.
  final Map<String, Object> headers;

  /// A null [value] with a status that has no body, a 1xx, a 204 or a
  /// 304, is sent as an empty stream, whose length is unknown, so that no
  /// `Content-Length` goes out, which RFC 9110 forbids on them; a null
  /// [value] with another status sends a `Content-Length` of zero.
  @override
  Response toResponse() {
    return switch (value) {
      null when status < 200 || status == 204 || status == 304 => Response.stream(
        statusCode: status,
        headers: headers,
        body: const Stream<List<int>>.empty(),
      ),
      null => Response(statusCode: status, headers: headers),
      final String text => Response(
        statusCode: status,
        headers: headers,
        body: text,
      ),
      final json => Response.json(
        statusCode: status,
        headers: headers,
        body: json,
      ),
    };
  }
}

/// A result refusing the request for [refusal].
///
/// It answers the status of [Refusal.kind] with the JSON of
/// [Refusal.toJson], and a `Retry-After` header in whole seconds, rounded
/// up, when [Refusal.retryAfter] gives a wait; throwing the [Refusal] from
/// the route answers the same.
///
/// ```dart
/// const Failure(Refusal.conflict('A todo has that title already.'));
/// // 409 {"error":{"kind":"conflict","message":"..."}}
/// ```
final class Failure extends Result<Never> {
  /// The result refusing for [refusal].
  const Failure(this.refusal);

  /// Why the request is refused.
  final Refusal refusal;

  /// The answer `engine_kit` writes for [refusal]: the status of its kind,
  /// its JSON body, and its `Retry-After` in whole seconds rounded up.
  @override
  Response toResponse() {
    final answer = refusalAnswer(
      refusal.kind.name,
      refusal.message,
      field: refusal.field,
      retryAfter: refusal.retryAfter,
    );
    return Response.bytes(
      statusCode: answer.status,
      headers: {
        HttpHeaders.contentTypeHeader: ContentType.json.value,
        if (answer.retryAfter case final wait?) HttpHeaders.retryAfterHeader: wait,
      },
      body: utf8.encode(answer.body),
    );
  }
}
