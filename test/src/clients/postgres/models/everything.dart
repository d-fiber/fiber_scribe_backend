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

import 'dart:typed_data';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';

import 'gen/capabilities/database.dart';

part 'everything.g.dart';

enum Mood { calm, busy }

@GenModel()
final class Receipt with _$Receipt {
  const Receipt({
    required this.id,
    required this.total,
    required this.at,
    required this.wait,
    required this.mood,
    required this.moods,
    required this.bytes,
    required this.address,
    required this.extra,
    this.note,
  });

  factory Receipt.fromJson(Map<String, Object?> json) => _$ReceiptFromJson(json);

  final String id;
  final int total;
  final DateTime at;
  final Duration wait;
  final Mood mood;
  final List<Mood> moods;
  final Uint8List bytes;
  final Address address;
  final Map<String, Object?> extra;
  final String? note;

  @override
  Map<String, Object?> toJson() => _$ReceiptToJson(this);
}
