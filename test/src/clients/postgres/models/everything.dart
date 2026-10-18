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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/capability.dart';

import 'gen/capabilities/database.dart';
import 'shop.dart';

part 'everything.g.dart';

enum Mood { calm, busy }

@database
DatabaseClient address(DatabaseClientBuilder t) => t
  ..compositeType()
  ..columns(
    (c) => c
      ..text('street')
      ..varchar('zip', 10, nullable: true),
  );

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

  factory Receipt.fromJson(Map<String, Object?> json) =>
      _$ReceiptFromJson(json);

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

@database
DatabaseClient everything(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'ownerId',
        nullable: true,
        owner: true,
        references: const Ref(customers),
      )
      ..boolean('flag')
      ..text('name', unique: true, collation: 'C')
      ..char('code', 3)
      ..text('note', nullable: true)
      ..smallint('small')
      ..integer('count', check: const Check.atLeast(0))
      ..bigint('big')
      ..real('ratio')
      ..doublePrecision('precise')
      ..numeric('price', precision: 20, scale: 4)
      ..bigserial('number')
      ..bytea('bytes')
      ..varbit('bits', length: 8)
      ..date('day')
      ..time('clock')
      ..time('clockZoned', withTimeZone: true)
      ..timestamptz('at')
      ..timestamp('naive')
      ..interval('wait')
      ..inet('address')
      ..cidr('network')
      ..macaddr('card')
      ..jsonb('payload')
      ..json<List<Object?>>('list')
      ..jsonb<Address>('document')
      ..point('spot')
      ..intRange('span')
      ..timestamptzRange('window')
      ..dateRange('days', nullable: true)
      ..enumeration<Mood>('mood')
      ..composite<Address>('home')
      ..text('tags', array: true)
      ..enumeration<Mood>('moods', array: true)
      ..text('secret', secret: true, nullable: true)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  );
