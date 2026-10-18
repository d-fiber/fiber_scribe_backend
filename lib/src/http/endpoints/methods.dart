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

/// The base of a class answering `GET`, and `HEAD` when its file has no
/// [Head] class, whose body is a [T].
abstract class Get<T> extends _BodyEndpoint<T> {
  /// A `GET` endpoint.
  const Get();

  @override
  HttpMethod get method => HttpMethod.get;
}

/// The base of a class answering `POST`, whose body is a [T].
abstract class Post<T> extends _BodyEndpoint<T> {
  /// A `POST` endpoint.
  const Post();

  @override
  HttpMethod get method => HttpMethod.post;
}

/// The base of a class answering `PUT`, whose body is a [T].
abstract class Put<T> extends _BodyEndpoint<T> {
  /// A `PUT` endpoint.
  const Put();

  @override
  HttpMethod get method => HttpMethod.put;
}

/// The base of a class answering `PATCH`, whose body is a [T].
abstract class Patch<T> extends _BodyEndpoint<T> {
  /// A `PATCH` endpoint.
  const Patch();

  @override
  HttpMethod get method => HttpMethod.patch;
}

/// The base of a class answering `DELETE`, whose body is a [T].
abstract class Delete<T> extends _BodyEndpoint<T> {
  /// A `DELETE` endpoint.
  const Delete();

  @override
  HttpMethod get method => HttpMethod.delete;
}

/// The base of a class answering `HEAD` in place of the [Get] of its file,
/// whose body is a [T].
abstract class Head<T> extends _BodyEndpoint<T> {
  /// A `HEAD` endpoint.
  const Head();

  @override
  HttpMethod get method => HttpMethod.head;
}

/// The base of a class answering `OPTIONS`, whose body is a [T].
abstract class Options<T> extends _BodyEndpoint<T> {
  /// An `OPTIONS` endpoint.
  const Options();

  @override
  HttpMethod get method => HttpMethod.options;
}
