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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/server/capabilities/capability.dart';

/// The storage, which opens when `BUCKET_URL` is set and brings its
/// reconciliation, a cron.
///
/// Its public objects are read from `PUBLIC_BUCKET_URL` when given.
///
/// ```dart
/// await const BucketOpening().open(opening); // false without BUCKET_URL
/// ```
@internal
final class BucketOpening implements Capability {
  /// The opening of the storage, which holds nothing.
  const BucketOpening();

  @override
  String get name => 'bucket';

  @override
  Future<bool> open(CapabilityOpening opening) async {
    final environment = opening.environment;
    final url = environment.get<String?>('BUCKET_URL');
    if (url == null) return false;
    await BucketCapability.open(
      url,
      publicUrl: environment.get<String?>('PUBLIC_BUCKET_URL'),
    );
    opening.addCron(BucketCapability.reconciliation);
    return true;
  }

  @override
  void start() {}

  @override
  Future<void> close() => BucketCapability.close();
}
