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

/// The kind of caller a route allows, which its `caller` returns.
///
/// scribe checks it before anything else runs: the body is not read, and
/// `call`, `send` or `receive` are not reached, for a call that does not
/// prove that kind, which is answered `401`. A route is open to anyone,
/// [anonymous], unless it overrides `caller`; the proven caller then
/// becomes `context.caller`. Being an administrator is not a kind: it is
/// the role of an account, checked in the route.
///
/// ```dart
/// class TodoList extends Pagination<Todo> {
///   @override
///   AllowedCaller get caller => AllowedCaller.authenticated;
///   ...
/// }
///
/// class StripeEvents extends Post<StripeEvent> {
///   @override
///   AllowedCaller get caller => AllowedCaller.webhook;
///
///   @override
///   Future<bool> verify(RequestContext context) async => ...;
///   ...
/// }
/// ```
enum AllowedCaller {
  /// Anyone, with nothing to prove.
  anonymous,

  /// An account, which a middleware above the route proved and recorded
  /// in the request scope, such as `bearerAuthentication` of an
  /// `AuthenticatedCaller`.
  authenticated,

  /// Another service, which proves the secret of the `INTERNAL_SECRET`
  /// variable in the `x-internal-secret` header; without the variable, no
  /// call proves it.
  service,

  /// The sender of a webhook, whose signature the route's own `verify`
  /// checks.
  webhook,
}
