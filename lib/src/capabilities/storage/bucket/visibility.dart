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

/// How an object is read.
///
/// It is not an access check, which belongs to the route: it is a way of
/// addressing. Public and private objects live in two buckets,
/// `<name>-public` and `<name>-private`, because Cloud Storage grants
/// public reading per bucket and not per prefix, and every provider must
/// work the same way.
///
/// Each case carries the `Cache-Control` its objects are written with, so
/// that every driver serves them alike.
///
/// ```dart
/// Visibility.public.cacheControl; // public, max-age=3600
/// ```
enum Visibility {
  /// Read without a token, at a stable address that an `<img>`, an email
  /// or a CDN can keep, and cached for an hour: the address of a new
  /// version changes with its checksum.
  public(cacheControl: 'public, max-age=3600'),

  /// Read only through a signed address, short-lived, that the route hands
  /// out once it has checked the caller's right, and never cached.
  private(cacheControl: 'private, no-store');

  /// A visibility whose objects are served with [cacheControl].
  const Visibility({required this.cacheControl});

  /// The `Cache-Control` an object of this visibility is written with.
  final String cacheControl;
}
