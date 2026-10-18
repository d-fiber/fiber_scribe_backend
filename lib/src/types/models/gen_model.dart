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

/// A model that only travels as JSON, a job in a queue or the payload of an
/// event, whose `fromJson` and `toJson` the generator of `scribe_cli` writes.
///
/// A payload crosses Valkey, SQS or Pub/Sub as JSON, and a `fromJson`
/// written by hand forgets a field or reads a date in the wrong zone. This
/// annotation gives the model the codecs of a row, without a table: it
/// describes JSON, not the database, which a `@database` function declares.
///
/// Each field is read and written by its Dart type: a `DateTime` as an ISO
/// 8601 string in UTC, a `Duration` in seconds, an enum by its name, a
/// nested model by its own JSON. The generator refuses a field whose type
/// has no JSON: anything but a `String`, a `bool`, an `int`, a `double`, a
/// `DateTime`, a `Duration`, a `Uint8List`, a `PgPoint`, an enum, a map, an
/// `Object?`, a class with `toJson`, or a list of one of those. The code
/// goes into the `.g.dart` part of the library, which the library declares.
///
/// Once the model is annotated, the generated server registers it by its
/// type:
///
/// ```dart
/// part 'invoice.g.dart';
///
/// @GenModel()
/// final class Invoice with _$Invoice {
///   const Invoice({required this.orderId, required this.totalCents});
///
///   factory Invoice.fromJson(Map<String, Object?> json) => _$InvoiceFromJson(json);
///
///   final String orderId;
///   final int totalCents;
///
///   @override
///   Map<String, Object?> toJson() => _$InvoiceToJson(this);
/// }
/// ```
@immutable
final class GenModel {
  /// A model that only travels as JSON.
  const GenModel();
}
