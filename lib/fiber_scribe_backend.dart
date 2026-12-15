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

/// The runtime of scribe in one import: every family of
/// `package:fiber_scribe_backend`, `types.dart`, `process.dart`, `http.dart`
/// and `capabilities.dart`, re-exported, so a project imports this file and nothing else;
/// `testing.dart` stays apart, for tests. The clients of the services,
/// Postgres, Valkey, AWS and Google, stay inside scribe: a project reaches
/// them only through its capabilities.
///
/// A route file declares one class per method it answers, extending `Get`,
/// `Post`, `Put`, `Patch`, `Delete`, `Head` or `Options`, typed by the
/// body it receives (`void` for none, a `JsonModel` of the project for
/// JSON); its `call` takes a `RequestContext` and that body, and returns a
/// `Result`: `Ok` with a value, `Failure` with a `Refusal`, or a whole
/// `Response`. A `_middleware.dart` file wraps every route of
/// its folder with a `Middleware`, which can hand values down with
/// `provider`. `scribe dev` and `scribe build` generate the server that puts
/// them together as `ScribeRoute`s of a `RouteTable`, each wrapped in the
/// `Pipeline` of its folders, and starts it. `basicAuthentication`, `bearerAuthentication` and
/// `cookieAuthentication` are middleware that answer 401 to a request
/// without valid credentials and provide the user to the routes below.
/// `webSocketHandler` upgrades a request to a WebSocket and hands the
/// `RouteSocket` to the route.
///
/// ```dart
/// // backend/lib/hello/[name].dart
/// import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
///
/// class HelloGet extends Get<void> {
///   @override
///   Future<Result> call(RequestContext<void> context) async {
///     return Ok({'hello': context.param('name')});
///   }
/// }
/// ```
library;

export 'package:fiber_scribe_services/fiber_scribe_services.dart';

export 'http.dart';
