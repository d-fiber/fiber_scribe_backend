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

import 'package:fiber_scribe_services/fiber_scribe_services.dart' show AuthCapability, AuthenticatedCaller;

import '../routing/pipeline.dart';
import 'authentication.dart';
import 'credentials.dart';

/// The middleware that proves the caller of each request by its
/// `Authorization: Bearer` access token, which the server puts around the
/// routes once `auth` is open.
///
/// A request without a bearer token passes as it came, anonymous, so a
/// route open to anyone still answers it, and a route that sets
/// `AllowedCaller.authenticated` refuses it with a 401. A token that
/// `AuthCapability.callerOf` does not accept is answered 401 and charged to
/// the address as a failed proof; one it accepts records its
/// [AuthenticatedCaller] in the scope of the request, where the owner filter
/// of the tables and `context.caller` read it. The header belongs to `auth`
/// from then on: a middleware of the project that reads another bearer token
/// would never see it.
///
/// ```dart
/// const Pipeline().addMiddleware(requestScope()).addMiddleware(accountAuthentication());
/// ```
Middleware accountAuthentication() => bearerAuthentication<AuthenticatedCaller>(
  authenticator: (context, token) => AuthCapability.callerOf(token),
  applies: (context) async => BearerToken.of(context.request) != null,
);
