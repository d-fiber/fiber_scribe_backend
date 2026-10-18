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

// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'everything.dart';

mixin _$Receipt implements JsonModel {}

Receipt _$ReceiptFromJson(Map<String, Object?> json) => Receipt(
  id: json['id']! as String,
  total: (json['total']! as num).toInt(),
  at: pgDecodeTimestamptz(json['at']),
  wait: pgDecodeInterval(json['wait']),
  mood: Mood.values.byName(json['mood']! as String),
  moods: [
    for (final item in json['moods']! as List)
      Mood.values.byName(item! as String),
  ],
  bytes: pgDecodeBytea(json['bytes']),
  address: Address.fromJson(json['address']! as Map<String, Object?>),
  extra: json['extra']! as Map<String, Object?>,
  note: json['note'] as String?,
);

Map<String, Object?> _$ReceiptToJson(Receipt value) => {
  'id': value.id,
  'total': value.total,
  'at': pgEncodeTimestamptz(value.at),
  'wait': pgEncodeInterval(value.wait),
  'mood': value.mood.name,
  'moods': [for (final item in value.moods) item.name],
  'bytes': pgEncodeBytea(value.bytes),
  'address': value.address.toJson(),
  'extra': value.extra,
  'note': value.note,
};
