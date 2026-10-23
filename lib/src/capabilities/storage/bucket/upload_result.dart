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

import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/types/values/size.dart';

/// What an upload ended as.
sealed class UploadResult {
  /// A result, built by one of the three subclasses.
  const UploadResult();
}

/// An upload written to the bucket and the index.
final class Stored extends UploadResult {
  /// An upload stored as [object].
  const Stored(this.object);

  /// The object as stored.
  final StoredObject object;
}

/// An upload larger than its storage client accepts, refused before any
/// write.
final class TooLarge extends UploadResult {
  /// A refusal naming the [limit].
  const TooLarge(this.limit);

  /// The largest size the client accepts.
  final Size limit;
}

/// An upload refused before any write for what it holds.
final class UploadRejected extends UploadResult {
  /// A refusal explained by [reason].
  const UploadRejected(this.reason);

  /// Why, in a sentence that can be shown to the person who sent the file:
  /// a type the client does not accept, bytes that are not of the type the
  /// name says, a malformed preview, or metadata that cannot be removed.
  final String reason;
}
