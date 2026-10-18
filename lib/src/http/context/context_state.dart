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

/// What a [RequestContext] carries besides its request: the parameters of
/// the route that matched, the parameters of every enclosing mount, and the
/// values middleware provided.
///
/// It is immutable and shared: a route, a mount or a [RequestContext.provide]
/// makes a new state that points at the old one, instead of copying a map
/// several times per request. The state only enters the shelf context when
/// a request crosses into shelf code (`_stashed`), and comes back out with
/// `_stateOf`.
final class _ContextState {
  /// The state of the given parts.
  const _ContextState({
    this.params = const {},
    this.mountedParams = const {},
    this.provided,
  });

  /// The parameters the innermost route captured, by name.
  final Map<String, String> params;

  /// The parameters every enclosing mount captured, by name.
  final Map<String, String> mountedParams;

  /// The last value provided, or null when none was.
  final _Provided? provided;

  /// This state with [params] as the parameters of the route that matched.
  _ContextState withParams(Map<String, String> params) {
    return _ContextState(
      params: params,
      mountedParams: mountedParams,
      provided: provided,
    );
  }

  /// This state inside a mount whose pattern matched [params], of which
  /// [captured], the parameters of the prefix, join the parameters of the
  /// enclosing mounts.
  _ContextState mountedWith(
    Map<String, String> params,
    Map<String, String> captured,
  ) {
    return _ContextState(
      params: params,
      mountedParams: {...mountedParams, ...captured},
      provided: provided,
    );
  }

  /// This state with [create] providing the values of type [T], which hides
  /// an earlier value of that type.
  _ContextState provide<T>(T Function() create) {
    return _ContextState(
      params: params,
      mountedParams: mountedParams,
      provided: _Provided(T, create, provided),
    );
  }

  /// What creates the value of type [T], or null when nothing provided one.
  Object? Function()? lookup<T>() {
    for (var link = provided; link != null; link = link.parent) {
      if (link.type == T) return link.create;
    }
    return null;
  }
}

/// One value a middleware provided, and the ones provided before it.
final class _Provided {
  /// The value of [type] that [create] returns, provided after [parent].
  const _Provided(this.type, this.create, this.parent);

  /// The type the value is read as.
  final Type type;

  /// What creates the value, at each read.
  final Object? Function() create;

  /// The value provided before this one, or null.
  final _Provided? parent;
}
