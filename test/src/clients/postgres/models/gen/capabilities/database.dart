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

import 'dart:io';
import 'dart:typed_data';
import 'package:scribe/scribe.dart';
import '../../everything.dart';
import '../../shop.dart';

/// A value of the composite type `address`, declared by `address` in `lib/everything.dart`.
final class Address implements JsonModel {
  /// The value of the given columns.
  const Address({required this.street, this.zip});

  /// The value [json] holds, as Postgres writes it.
  factory Address.fromJson(Map<String, Object?> json) =>
      _$AddressFromJson(json);

  /// The column `street` of `address`.
  final String street;

  /// The column `zip` of `address`.
  final String? zip;

  @override
  Map<String, Object?> toJson() => _$AddressToJson(this);
}

Address _$AddressFromJson(Map<String, Object?> json) =>
    Address(street: json['street']! as String, zip: json['zip'] as String?);

Map<String, Object?> _$AddressToJson(Address value) => {
  'street': value.street,
  'zip': value.zip,
};

/// The identifier of a row of [Everything].
extension type const EverythingId(String value) implements String {}

/// A row of `everything`, declared by `everything` in `lib/everything.dart`.
final class Everything implements JsonModel {
  /// The row of the given columns.
  const Everything({
    required this.id,
    required this.flag,
    required this.name,
    required this.code,
    required this.small,
    required this.count,
    required this.big,
    required this.ratio,
    required this.precise,
    required this.price,
    required this.number,
    required this.bytes,
    required this.bits,
    required this.day,
    required this.clock,
    required this.clockZoned,
    required this.at,
    required this.naive,
    required this.wait,
    required this.address,
    required this.network,
    required this.card,
    required this.payload,
    required this.list,
    required this.document,
    required this.spot,
    required this.span,
    required this.window,
    required this.mood,
    required this.home,
    required this.tags,
    required this.moods,
    required this.createdAt,
    this.ownerId,
    this.note,
    this.days,
    this.secret,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Everything.fromJson(Map<String, Object?> json) =>
      _$EverythingFromJson(json);

  /// The column `id` of `everything`.
  final EverythingId id;

  /// The column `owner_id` of `everything`.
  final CustomerId? ownerId;

  /// The column `flag` of `everything`.
  final bool flag;

  /// The column `name` of `everything`.
  final String name;

  /// The column `code` of `everything`.
  final String code;

  /// The column `note` of `everything`.
  final String? note;

  /// The column `small` of `everything`.
  final int small;

  /// The column `count` of `everything`.
  final int count;

  /// The column `big` of `everything`.
  final int big;

  /// The column `ratio` of `everything`.
  final double ratio;

  /// The column `precise` of `everything`.
  final double precise;

  /// The column `price` of `everything`.
  final Decimal price;

  /// The column `number` of `everything`.
  final int number;

  /// The column `bytes` of `everything`.
  final Uint8List bytes;

  /// The column `bits` of `everything`.
  final String bits;

  /// The column `day` of `everything`.
  final DateTime day;

  /// The column `clock` of `everything`.
  final Duration clock;

  /// The column `clock_zoned` of `everything`.
  final Duration clockZoned;

  /// The column `at` of `everything`.
  final DateTime at;

  /// The column `naive` of `everything`.
  final DateTime naive;

  /// The column `wait` of `everything`.
  final Duration wait;

  /// The column `address` of `everything`.
  final InternetAddress address;

  /// The column `network` of `everything`.
  final PgCidr network;

  /// The column `card` of `everything`.
  final MacAddress card;

  /// The column `payload` of `everything`.
  final Map<String, Object?> payload;

  /// The column `list` of `everything`.
  final List<Object?> list;

  /// The column `document` of `everything`.
  final Address document;

  /// The column `spot` of `everything`.
  final PgPoint spot;

  /// The column `span` of `everything`.
  final PgRange<int> span;

  /// The column `window` of `everything`.
  final PgRange<DateTime> window;

  /// The column `days` of `everything`.
  final PgRange<DateTime>? days;

  /// The column `mood` of `everything`.
  final Mood mood;

  /// The column `home` of `everything`.
  final Address home;

  /// The column `tags` of `everything`.
  final List<String> tags;

  /// The column `moods` of `everything`.
  final List<Mood> moods;

  /// The column `secret` of `everything`.
  final String? secret;

  /// The column `created_at` of `everything`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$EverythingToJson(this);
}

Everything _$EverythingFromJson(Map<String, Object?> json) => Everything(
  id: json['id']! as EverythingId,
  ownerId: json['owner_id'] as CustomerId?,
  flag: json['flag']! as bool,
  name: json['name']! as String,
  code: json['code']! as String,
  note: json['note'] as String?,
  small: (json['small']! as num).toInt(),
  count: (json['count']! as num).toInt(),
  big: (json['big']! as num).toInt(),
  ratio: pgDecodeFloat(json['ratio']),
  precise: pgDecodeFloat(json['precise']),
  price: pgDecodeNumeric(json['price']),
  number: (json['number']! as num).toInt(),
  bytes: pgDecodeBytea(json['bytes']),
  bits: json['bits']! as String,
  day: pgDecodeDate(json['day']),
  clock: pgDecodeTime(json['clock']),
  clockZoned: pgDecodeTime(json['clock_zoned']),
  at: pgDecodeTimestamptz(json['at']),
  naive: pgDecodeTimestamp(json['naive']),
  wait: pgDecodeInterval(json['wait']),
  address: pgDecodeInet(json['address']),
  network: pgDecodeCidr(json['network']),
  card: pgDecodeMacaddr(json['card']),
  payload: json['payload']! as Map<String, Object?>,
  list: json['list']! as List<Object?>,
  document: Address.fromJson(json['document']! as Map<String, Object?>),
  spot: PgPoint.parse(json['spot']! as String),
  span: pgDecodeIntRange(json['span']),
  window: pgDecodeTimestamptzRange(json['window']),
  days: json['days'] == null ? null : pgDecodeDateRange(json['days']),
  mood: Mood.values.byName(json['mood']! as String),
  home: Address.fromJson(json['home']! as Map<String, Object?>),
  tags: [for (final item in json['tags']! as List) item! as String],
  moods: [
    for (final item in json['moods']! as List)
      Mood.values.byName(item! as String),
  ],
  secret: json['secret'] as String?,
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$EverythingToJson(Everything value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'flag': value.flag,
  'name': value.name,
  'code': value.code,
  'note': value.note,
  'small': value.small,
  'count': value.count,
  'big': value.big,
  'ratio': pgEncodeFloat(value.ratio),
  'precise': pgEncodeFloat(value.precise),
  'price': pgEncodeNumeric(value.price),
  'number': value.number,
  'bytes': pgEncodeBytea(value.bytes),
  'bits': value.bits,
  'day': pgEncodeDate(value.day),
  'clock': pgEncodeTime(value.clock),
  'clock_zoned': pgEncodeTime(value.clockZoned, withTimeZone: true),
  'at': pgEncodeTimestamptz(value.at),
  'naive': pgEncodeTimestamp(value.naive),
  'wait': pgEncodeInterval(value.wait),
  'address': pgEncodeInet(value.address),
  'network': pgEncodeCidr(value.network),
  'card': value.card,
  'payload': value.payload,
  'list': value.list,
  'document': value.document.toJson(),
  'spot': value.spot.toString(),
  'span': pgEncodeIntRange(value.span),
  'window': pgEncodeTimestamptzRange(value.window),
  'days': value.days == null ? null : pgEncodeDateRange(value.days!),
  'mood': value.mood.name,
  'home': value.home.toJson(),
  'tags': value.tags,
  'moods': [for (final item in value.moods) item.name],
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [Everything] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class EverythingDraft {
  /// A row of [Everything] to write.
  const EverythingDraft({
    required this.id,
    required this.flag,
    required this.name,
    required this.code,
    required this.small,
    required this.count,
    required this.big,
    required this.ratio,
    required this.precise,
    required this.price,
    required this.bytes,
    required this.bits,
    required this.day,
    required this.clock,
    required this.clockZoned,
    required this.at,
    required this.naive,
    required this.wait,
    required this.address,
    required this.network,
    required this.card,
    required this.payload,
    required this.list,
    required this.document,
    required this.spot,
    required this.span,
    required this.window,
    required this.mood,
    required this.home,
    required this.tags,
    required this.moods,
    this.ownerId,
    this.note,
    this.days,
    this.secret,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory EverythingDraft.of(Everything row) => EverythingDraft(
    id: row.id,
    ownerId: row.ownerId,
    flag: row.flag,
    name: row.name,
    code: row.code,
    note: row.note,
    small: row.small,
    count: row.count,
    big: row.big,
    ratio: row.ratio,
    precise: row.precise,
    price: row.price,
    bytes: row.bytes,
    bits: row.bits,
    day: row.day,
    clock: row.clock,
    clockZoned: row.clockZoned,
    at: row.at,
    naive: row.naive,
    wait: row.wait,
    address: row.address,
    network: row.network,
    card: row.card,
    payload: row.payload,
    list: row.list,
    document: row.document,
    spot: row.spot,
    span: row.span,
    window: row.window,
    days: row.days,
    mood: row.mood,
    home: row.home,
    tags: row.tags,
    moods: row.moods,
    secret: row.secret,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory EverythingDraft.sample({
    required Address document,
    required Address home,
    EverythingId? id,
    CustomerId? ownerId,
    bool? flag,
    String? name,
    String? code,
    String? note,
    int? small,
    int? count,
    int? big,
    double? ratio,
    double? precise,
    Decimal? price,
    Uint8List? bytes,
    String? bits,
    DateTime? day,
    Duration? clock,
    Duration? clockZoned,
    DateTime? at,
    DateTime? naive,
    Duration? wait,
    InternetAddress? address,
    PgCidr? network,
    MacAddress? card,
    Map<String, Object?>? payload,
    List<Object?>? list,
    PgPoint? spot,
    PgRange<int>? span,
    PgRange<DateTime>? window,
    PgRange<DateTime>? days,
    Mood? mood,
    List<String>? tags,
    List<Mood>? moods,
    String? secret,
    DateTime? createdAt,
  }) => EverythingDraft(
    id: id ?? EverythingId(Identifier.next()),
    ownerId: ownerId,
    flag: flag ?? false,
    name: name ?? 'sample',
    code: code ?? 'sam',
    note: note,
    small: small ?? 0,
    count: count ?? 0,
    big: big ?? 0,
    ratio: ratio ?? 0.0,
    precise: precise ?? 0.0,
    price: price ?? Decimal.zero,
    bytes: bytes ?? Uint8List(0),
    bits: bits ?? '00000000',
    day: day ?? DateTime.utc(2026),
    clock: clock ?? Duration.zero,
    clockZoned: clockZoned ?? Duration.zero,
    at: at ?? DateTime.utc(2026),
    naive: naive ?? DateTime.utc(2026),
    wait: wait ?? Duration.zero,
    address: address ?? InternetAddress('127.0.0.1'),
    network: network ?? PgCidr.parse('10.0.0.0/8'),
    card: card ?? MacAddress.parse('00:00:00:00:00:00'),
    payload: payload ?? const {},
    list: list ?? const [],
    document: document,
    spot: spot ?? const PgPoint(0, 0),
    span: span ?? const PgRange.empty(),
    window: window ?? const PgRange.empty(),
    days: days,
    mood: mood ?? Mood.values.first,
    home: home,
    tags: tags ?? const [],
    moods: moods ?? const [],
    secret: secret,
    createdAt: createdAt,
  );

  /// The column `id`.
  final EverythingId id;

  /// The column `owner_id`.
  final CustomerId? ownerId;

  /// The column `flag`.
  final bool flag;

  /// The column `name`.
  final String name;

  /// The column `code`.
  final String code;

  /// The column `note`.
  final String? note;

  /// The column `small`.
  final int small;

  /// The column `count`.
  final int count;

  /// The column `big`.
  final int big;

  /// The column `ratio`.
  final double ratio;

  /// The column `precise`.
  final double precise;

  /// The column `price`.
  final Decimal price;

  /// The column `bytes`.
  final Uint8List bytes;

  /// The column `bits`.
  final String bits;

  /// The column `day`.
  final DateTime day;

  /// The column `clock`.
  final Duration clock;

  /// The column `clock_zoned`.
  final Duration clockZoned;

  /// The column `at`.
  final DateTime at;

  /// The column `naive`.
  final DateTime naive;

  /// The column `wait`.
  final Duration wait;

  /// The column `address`.
  final InternetAddress address;

  /// The column `network`.
  final PgCidr network;

  /// The column `card`.
  final MacAddress card;

  /// The column `payload`.
  final Map<String, Object?> payload;

  /// The column `list`.
  final List<Object?> list;

  /// The column `document`.
  final Address document;

  /// The column `spot`.
  final PgPoint spot;

  /// The column `span`.
  final PgRange<int> span;

  /// The column `window`.
  final PgRange<DateTime> window;

  /// The column `days`.
  final PgRange<DateTime>? days;

  /// The column `mood`.
  final Mood mood;

  /// The column `home`.
  final Address home;

  /// The column `tags`.
  final List<String> tags;

  /// The column `moods`.
  final List<Mood> moods;

  /// The column `secret`.
  final String? secret;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$EverythingDraftToRow(EverythingDraft value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'flag': value.flag,
  'name': value.name,
  'code': pgLimitLength(value.code, 3, 'code'),
  'note': value.note,
  'small': pgLimitInt(value.small, 16, 'small'),
  'count': pgCheckRange(pgLimitInt(value.count, 32, 'count'), 0, null, 'count'),
  'big': value.big,
  'ratio': pgEncodeFloat(value.ratio),
  'precise': pgEncodeFloat(value.precise),
  'price': pgEncodeNumeric(pgLimitDecimal(value.price, 20, 4, 'price')),
  'bytes': pgEncodeBytea(value.bytes),
  'bits': pgLimitBits(value.bits, 8, 'bits'),
  'day': pgEncodeDate(value.day),
  'clock': pgEncodeTime(value.clock),
  'clock_zoned': pgEncodeTime(value.clockZoned, withTimeZone: true),
  'at': pgEncodeTimestamptz(value.at),
  'naive': pgEncodeTimestamp(value.naive),
  'wait': pgEncodeInterval(value.wait),
  'address': pgEncodeInet(value.address),
  'network': pgEncodeCidr(value.network),
  'card': value.card,
  'payload': value.payload,
  'list': value.list,
  'document': value.document.toJson(),
  'spot': value.spot.toString(),
  'span': pgEncodeIntRange(value.span),
  'window': pgEncodeTimestamptzRange(value.window),
  'days': value.days == null ? null : pgEncodeDateRange(value.days!),
  'mood': value.mood.name,
  'home': value.home.toJson(),
  'tags': value.tags,
  'moods': [for (final item in value.moods) item.name],
  'secret': value.secret,
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [Everything], on which a `where` writes its conditions.
final class EverythingWhere extends Where<EverythingWhere> {
  @override
  EverythingWhere fresh() => EverythingWhere();

  /// The column `id`.
  Field<EverythingWhere, EverythingId> get id =>
      equality<EverythingId>('id', (json) => json! as EverythingId);

  /// The column `owner_id`.
  NullableField<EverythingWhere, CustomerId> get ownerId =>
      nullableEquality<CustomerId>('owner_id', (json) => json as CustomerId?);

  /// The column `flag`.
  Field<EverythingWhere, bool> get flag =>
      equality<bool>('flag', (json) => json! as bool);

  /// The column `name`.
  TextField<EverythingWhere, String> get name =>
      text<String>('name', (json) => json! as String);

  /// The column `code`.
  TextField<EverythingWhere, String> get code =>
      text<String>('code', (json) => json! as String);

  /// The column `note`.
  NullableTextField<EverythingWhere, String> get note =>
      nullableText<String>('note', (json) => json as String?);

  /// The column `small`.
  OrderedField<EverythingWhere, int> get small =>
      ordered<int>('small', (json) => (json! as num).toInt());

  /// The column `count`.
  OrderedField<EverythingWhere, int> get count =>
      ordered<int>('count', (json) => (json! as num).toInt());

  /// The column `big`.
  OrderedField<EverythingWhere, int> get big =>
      ordered<int>('big', (json) => (json! as num).toInt());

  /// The column `ratio`.
  OrderedField<EverythingWhere, double> get ratio =>
      ordered<double>('ratio', pgDecodeFloat, pgEncodeFloat);

  /// The column `precise`.
  OrderedField<EverythingWhere, double> get precise =>
      ordered<double>('precise', pgDecodeFloat, pgEncodeFloat);

  /// The column `price`.
  OrderedField<EverythingWhere, Decimal> get price =>
      ordered<Decimal>('price', pgDecodeNumeric, pgEncodeNumeric);

  /// The column `number`.
  OrderedField<EverythingWhere, int> get number =>
      ordered<int>('number', (json) => (json! as num).toInt());

  /// The column `bytes`.
  Field<EverythingWhere, Uint8List> get bytes =>
      equality<Uint8List>('bytes', pgDecodeBytea, pgEncodeBytea);

  /// The column `bits`.
  Field<EverythingWhere, String> get bits =>
      equality<String>('bits', (json) => json! as String);

  /// The column `day`.
  OrderedField<EverythingWhere, DateTime> get day =>
      ordered<DateTime>('day', pgDecodeDate, pgEncodeDate);

  /// The column `clock`.
  OrderedField<EverythingWhere, Duration> get clock =>
      ordered<Duration>('clock', pgDecodeTime, pgEncodeTime);

  /// The column `clock_zoned`.
  OrderedField<EverythingWhere, Duration> get clockZoned => ordered<Duration>(
    'clock_zoned',
    pgDecodeTime,
    (value) => pgEncodeTime(value, withTimeZone: true),
  );

  /// The column `at`.
  OrderedField<EverythingWhere, DateTime> get at =>
      ordered<DateTime>('at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `naive`.
  OrderedField<EverythingWhere, DateTime> get naive =>
      ordered<DateTime>('naive', pgDecodeTimestamp, pgEncodeTimestamp);

  /// The column `wait`.
  OrderedField<EverythingWhere, Duration> get wait =>
      ordered<Duration>('wait', pgDecodeInterval, pgEncodeInterval);

  /// The column `address`.
  Field<EverythingWhere, InternetAddress> get address =>
      equality<InternetAddress>('address', pgDecodeInet, pgEncodeInet);

  /// The column `network`.
  Field<EverythingWhere, PgCidr> get network =>
      equality<PgCidr>('network', pgDecodeCidr, pgEncodeCidr);

  /// The column `card`.
  Field<EverythingWhere, MacAddress> get card =>
      equality<MacAddress>('card', pgDecodeMacaddr);

  /// The column `payload`.
  JsonField<EverythingWhere, Map<String, Object?>> get payload =>
      json<Map<String, Object?>>(
        'payload',
        (json) => json! as Map<String, Object?>,
      );

  /// The column `list`.
  OpaqueField<EverythingWhere> get list => opaque('list');

  /// The column `document`.
  JsonField<EverythingWhere, Address> get document => json<Address>(
    'document',
    (json) => Address.fromJson(json! as Map<String, Object?>),
  );

  /// The column `spot`.
  OpaqueField<EverythingWhere> get spot => opaque('spot');

  /// The column `span`.
  Field<EverythingWhere, PgRange<int>> get span =>
      equality<PgRange<int>>('span', pgDecodeIntRange, pgEncodeIntRange);

  /// The column `window`.
  Field<EverythingWhere, PgRange<DateTime>> get window =>
      equality<PgRange<DateTime>>(
        'window',
        pgDecodeTimestamptzRange,
        pgEncodeTimestamptzRange,
      );

  /// The column `days`.
  NullableField<EverythingWhere, PgRange<DateTime>> get days =>
      nullableEquality<PgRange<DateTime>>(
        'days',
        (json) => json == null ? null : pgDecodeDateRange(json),
        pgEncodeDateRange,
      );

  /// The column `mood`.
  Field<EverythingWhere, Mood> get mood => equality<Mood>(
    'mood',
    (json) => Mood.values.byName(json! as String),
    (value) => value.name,
  );

  /// The column `home`.
  OpaqueField<EverythingWhere> get home => opaque('home');

  /// The column `tags`.
  ArrayField<EverythingWhere, String> get tags => array<String>(
    'tags',
    (json) => [for (final item in json! as List) item! as String],
  );

  /// The column `moods`.
  ArrayField<EverythingWhere, Mood> get moods => array<Mood>(
    'moods',
    (json) => [
      for (final item in json! as List) Mood.values.byName(item! as String),
    ],
    (value) => value.name,
  );

  /// The column `secret`.
  NullableTextField<EverythingWhere, String> get secret =>
      nullableText<String>('secret', (json) => json as String?);

  /// The column `created_at`.
  OrderedField<EverythingWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Everything] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class EverythingUpdate extends Updates<EverythingUpdate> {
  /// Sets the column `flag`.
  // ignore: avoid_positional_boolean_parameters
  EverythingUpdate flag(bool value) => assign('flag', value);

  /// Sets the column `name`.
  EverythingUpdate name(String value) => assign('name', value);

  /// Sets the column `code`.
  EverythingUpdate code(String value) =>
      assign('code', pgLimitLength(value, 3, 'code'));

  /// Sets the column `note`.
  EverythingUpdate note(String? value) => assign('note', value);

  /// Sets the column `small`.
  EverythingUpdate small(int value) =>
      assign('small', pgLimitInt(value, 16, 'small'));

  /// Adds [by] to the column `small` in the database, `small + by`, which
  /// reads no value first and so loses no change made meanwhile.
  EverythingUpdate incrementSmall(int by) => increase('small', by);

  /// Sets the column `count`.
  EverythingUpdate count(int value) => assign(
    'count',
    pgCheckRange(pgLimitInt(value, 32, 'count'), 0, null, 'count'),
  );

  /// Adds [by] to the column `count` in the database, `count + by`, which
  /// reads no value first and so loses no change made meanwhile.
  EverythingUpdate incrementCount(int by) => increase('count', by);

  /// Sets the column `big`.
  EverythingUpdate big(int value) => assign('big', value);

  /// Adds [by] to the column `big` in the database, `big + by`, which
  /// reads no value first and so loses no change made meanwhile.
  EverythingUpdate incrementBig(int by) => increase('big', by);

  /// Sets the column `ratio`.
  EverythingUpdate ratio(double value) => assign('ratio', pgEncodeFloat(value));

  /// Adds [by] to the column `ratio` in the database, `ratio + by`, which
  /// reads no value first and so loses no change made meanwhile.
  EverythingUpdate incrementRatio(double by) => increase('ratio', by);

  /// Sets the column `precise`.
  EverythingUpdate precise(double value) =>
      assign('precise', pgEncodeFloat(value));

  /// Adds [by] to the column `precise` in the database, `precise + by`, which
  /// reads no value first and so loses no change made meanwhile.
  EverythingUpdate incrementPrecise(double by) => increase('precise', by);

  /// Sets the column `price`.
  EverythingUpdate price(Decimal value) =>
      assign('price', pgEncodeNumeric(pgLimitDecimal(value, 20, 4, 'price')));

  /// Sets the column `bytes`.
  EverythingUpdate bytes(Uint8List value) =>
      assign('bytes', pgEncodeBytea(value));

  /// Sets the column `bits`.
  EverythingUpdate bits(String value) =>
      assign('bits', pgLimitBits(value, 8, 'bits'));

  /// Sets the column `day`.
  EverythingUpdate day(DateTime value) => assign('day', pgEncodeDate(value));

  /// Sets the column `clock`.
  EverythingUpdate clock(Duration value) =>
      assign('clock', pgEncodeTime(value));

  /// Sets the column `clock_zoned`.
  EverythingUpdate clockZoned(Duration value) =>
      assign('clock_zoned', pgEncodeTime(value, withTimeZone: true));

  /// Sets the column `at`.
  EverythingUpdate at(DateTime value) =>
      assign('at', pgEncodeTimestamptz(value));

  /// Sets the column `naive`.
  EverythingUpdate naive(DateTime value) =>
      assign('naive', pgEncodeTimestamp(value));

  /// Sets the column `wait`.
  EverythingUpdate wait(Duration value) =>
      assign('wait', pgEncodeInterval(value));

  /// Sets the column `address`.
  EverythingUpdate address(InternetAddress value) =>
      assign('address', pgEncodeInet(value));

  /// Sets the column `network`.
  EverythingUpdate network(PgCidr value) =>
      assign('network', pgEncodeCidr(value));

  /// Sets the column `card`.
  EverythingUpdate card(MacAddress value) => assign('card', value);

  /// Sets the column `payload`.
  EverythingUpdate payload(Map<String, Object?> value) =>
      assign('payload', value);

  /// Sets the column `list`.
  EverythingUpdate list(List<Object?> value) => assign('list', value);

  /// Sets the column `document`.
  EverythingUpdate document(Address value) =>
      assign('document', value.toJson());

  /// Sets the column `spot`.
  EverythingUpdate spot(PgPoint value) => assign('spot', value.toString());

  /// Sets the column `span`.
  EverythingUpdate span(PgRange<int> value) =>
      assign('span', pgEncodeIntRange(value));

  /// Sets the column `window`.
  EverythingUpdate window(PgRange<DateTime> value) =>
      assign('window', pgEncodeTimestamptzRange(value));

  /// Sets the column `days`.
  EverythingUpdate days(PgRange<DateTime>? value) =>
      assign('days', value == null ? null : pgEncodeDateRange(value));

  /// Sets the column `mood`.
  EverythingUpdate mood(Mood value) => assign('mood', value.name);

  /// Sets the column `home`.
  EverythingUpdate home(Address value) => assign('home', value.toJson());

  /// Sets the column `tags`.
  EverythingUpdate tags(List<String> value) => assign('tags', value);

  /// Sets the column `moods`.
  EverythingUpdate moods(List<Mood> value) =>
      assign('moods', [for (final item in value) item.name]);

  /// Sets the column `secret`.
  EverythingUpdate secret(String? value) => assign('secret', value);

  /// Sets the column `created_at`.
  EverythingUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `everything`, whose rows are [Everything], keyed by [EverythingId]
/// and written from [EverythingDraft].
final everythingTable =
    TableClient<
      Everything,
      EverythingId,
      EverythingWhere,
      EverythingUpdate,
      EverythingDraft
    >(
      const TableSchema(
        'everything',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'owner_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: false,
            references: ForeignKey('customers', 'id'),
          ),
          ColumnSchema(
            name: 'flag',
            sqlType: 'boolean',
            catalogType: 'boolean',
            notNull: true,
          ),
          ColumnSchema(
            name: 'name',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            unique: true,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'code',
            sqlType: 'char(3)',
            catalogType: 'character(3)',
            notNull: true,
          ),
          ColumnSchema(
            name: 'note',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'small',
            sqlType: 'smallint',
            catalogType: 'smallint',
            notNull: true,
          ),
          ColumnSchema(
            name: 'count',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
            check: 'count >= 0',
          ),
          ColumnSchema(
            name: 'big',
            sqlType: 'bigint',
            catalogType: 'bigint',
            notNull: true,
          ),
          ColumnSchema(
            name: 'ratio',
            sqlType: 'real',
            catalogType: 'real',
            notNull: true,
          ),
          ColumnSchema(
            name: 'precise',
            sqlType: 'double precision',
            catalogType: 'double precision',
            notNull: true,
          ),
          ColumnSchema(
            name: 'price',
            sqlType: 'numeric(20, 4)',
            catalogType: 'numeric(20,4)',
            notNull: true,
          ),
          ColumnSchema(
            name: 'number',
            sqlType: 'bigserial',
            catalogType: 'bigint',
            notNull: true,
          ),
          ColumnSchema(
            name: 'bytes',
            sqlType: 'bytea',
            catalogType: 'bytea',
            notNull: true,
          ),
          ColumnSchema(
            name: 'bits',
            sqlType: 'varbit(8)',
            catalogType: 'bit varying(8)',
            notNull: true,
          ),
          ColumnSchema(
            name: 'day',
            sqlType: 'date',
            catalogType: 'date',
            notNull: true,
          ),
          ColumnSchema(
            name: 'clock',
            sqlType: 'time without time zone',
            catalogType: 'time without time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'clock_zoned',
            sqlType: 'time with time zone',
            catalogType: 'time with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'naive',
            sqlType: 'timestamp',
            catalogType: 'timestamp without time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'wait',
            sqlType: 'interval',
            catalogType: 'interval',
            notNull: true,
          ),
          ColumnSchema(
            name: 'address',
            sqlType: 'inet',
            catalogType: 'inet',
            notNull: true,
          ),
          ColumnSchema(
            name: 'network',
            sqlType: 'cidr',
            catalogType: 'cidr',
            notNull: true,
          ),
          ColumnSchema(
            name: 'card',
            sqlType: 'macaddr',
            catalogType: 'macaddr',
            notNull: true,
          ),
          ColumnSchema(
            name: 'payload',
            sqlType: 'jsonb',
            catalogType: 'jsonb',
            notNull: true,
          ),
          ColumnSchema(
            name: 'list',
            sqlType: 'json',
            catalogType: 'json',
            notNull: true,
          ),
          ColumnSchema(
            name: 'document',
            sqlType: 'jsonb',
            catalogType: 'jsonb',
            notNull: true,
          ),
          ColumnSchema(
            name: 'spot',
            sqlType: 'point',
            catalogType: 'point',
            notNull: true,
          ),
          ColumnSchema(
            name: 'span',
            sqlType: 'int4range',
            catalogType: 'int4range',
            notNull: true,
          ),
          ColumnSchema(
            name: 'window',
            sqlType: 'tstzrange',
            catalogType: 'tstzrange',
            notNull: true,
          ),
          ColumnSchema(
            name: 'days',
            sqlType: 'daterange',
            catalogType: 'daterange',
            notNull: false,
          ),
          ColumnSchema(
            name: 'mood',
            sqlType: 'mood',
            catalogType: 'mood',
            notNull: true,
          ),
          ColumnSchema(
            name: 'home',
            sqlType: 'address',
            catalogType: 'address',
            notNull: true,
          ),
          ColumnSchema(
            name: 'tags',
            sqlType: 'text[]',
            catalogType: 'text[]',
            notNull: true,
          ),
          ColumnSchema(
            name: 'moods',
            sqlType: 'mood[]',
            catalogType: 'mood[]',
            notNull: true,
          ),
          ColumnSchema(
            name: 'secret',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            secret: true,
          ),
          ColumnSchema(
            name: 'created_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
        ],
        enums: [
          EnumSchema('mood', ['calm', 'busy']),
        ],
        composites: [
          CompositeSchema('address', [
            ('street', 'text'),
            ('zip', 'varchar(10)'),
          ]),
        ],
        owner: 'owner_id',
      ),
      read: _$EverythingFromJson,
      write: _$EverythingDraftToRow,
      columns: EverythingWhere.new,
      updates: EverythingUpdate.new,

      owner: 'owner_id',
    );

/// The queries of [everythingTable] past its owner filter.
extension EverythingUnscoped
    on
        TableClient<
          Everything,
          EverythingId,
          EverythingWhere,
          EverythingUpdate,
          EverythingDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Everything,
    EverythingId,
    EverythingWhere,
    EverythingUpdate,
    EverythingDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [everythingTable] to another owner.
extension EverythingTransfer
    on FilteredQuery<Everything, EverythingWhere, EverythingUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The lookups of [everythingTable] by its unique columns.
extension EverythingTableLookups
    on
        TableClient<
          Everything,
          EverythingId,
          EverythingWhere,
          EverythingUpdate,
          EverythingDraft
        > {
  /// The row whose `name` is [name], or null; the column is unique,
  /// so there is at most one.
  Future<Everything?> findByName(String name) =>
      where((o) => o.name.eq(name)).one();

  /// Writes [value], replacing the row whose `name` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Everything>> upsertByName(EverythingDraft value) =>
      // ignore: invalid_use_of_internal_member
      session.upsertOn('name', value);
}

/// The lookups of a session of [everythingTable] by its unique columns.
extension EverythingSessionLookups
    on
        TableSession<
          Everything,
          EverythingId,
          EverythingWhere,
          EverythingUpdate,
          EverythingDraft
        > {
  /// The row whose `name` is [name], or null; the column is unique,
  /// so there is at most one.
  Future<Everything?> findByName(String name) =>
      where((o) => o.name.eq(name)).one();

  /// Writes [value], replacing the row whose `name` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Everything>> upsertByName(EverythingDraft value) =>
      // ignore: invalid_use_of_internal_member
      upsertOn('name', value);
}

/// The rows of [everythingTable] that reference a row of [customerTable]
/// through `owner_id`, read with it by `include`.
extension EverythingOfCustomer on CustomerWhere {
  /// The rows of [everythingTable] whose `owner_id` names this row.
  HasMany<CustomerWhere, Customer, Everything, EverythingWhere, Everything>
  get everythings => HasMany.of(everythingTable, 'owner_id', 'id', this);
}

/// The row of [customerTable] that a row of [everythingTable] names in
/// `owner_id`, read with it by `include`.
extension EverythingOwnerIdRow on EverythingWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<EverythingWhere, Everything, Customer, CustomerWhere, Customer>
  get owner => BelongsTo.of(customerTable, 'owner_id', 'id', this);
}

/// The identifier of a row of [Parcel].
extension type const ParcelId(String value) implements String {}

/// A row of `parcels`, declared by `parcels` in `lib/reactions.dart`.
final class Parcel implements JsonModel {
  /// The row of the given columns.
  const Parcel({
    required this.id,
    required this.status,
    required this.placedAt,
    this.notes,
    this.extra,
    this.price,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Parcel.fromJson(Map<String, Object?> json) => _$ParcelFromJson(json);

  /// The column `id` of `parcels`.
  final ParcelId id;

  /// The column `status` of `parcels`.
  final String status;

  /// The column `notes` of `parcels`.
  final String? notes;

  /// The column `extra` of `parcels`.
  final Object? extra;

  /// The column `price` of `parcels`.
  final Decimal? price;

  /// The column `placed_at` of `parcels`.
  final DateTime placedAt;

  @override
  Map<String, Object?> toJson() => _$ParcelToJson(this);
}

Parcel _$ParcelFromJson(Map<String, Object?> json) => Parcel(
  id: json['id']! as ParcelId,
  status: json['status']! as String,
  notes: json['notes'] as String?,
  extra: json['extra'],
  price: json['price'] == null ? null : pgDecodeNumeric(json['price']),
  placedAt: pgDecodeTimestamptz(json['placed_at']),
);

Map<String, Object?> _$ParcelToJson(Parcel value) => {
  'id': value.id,
  'status': value.status,
  'notes': value.notes,
  'extra': value.extra,
  'price': value.price == null ? null : pgEncodeNumeric(value.price!),
  'placed_at': pgEncodeTimestamptz(value.placedAt),
};

/// The values an insert or an upsert of [Parcel] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class ParcelDraft {
  /// A row of [Parcel] to write.
  const ParcelDraft({
    required this.id,
    required this.status,
    this.notes,
    this.extra,
    this.price,
    this.placedAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory ParcelDraft.of(Parcel row) => ParcelDraft(
    id: row.id,
    status: row.status,
    notes: row.notes,
    extra: row.extra,
    price: row.price,
    placedAt: row.placedAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory ParcelDraft.sample({
    ParcelId? id,
    String? status,
    String? notes,
    Object? extra,
    Decimal? price,
    DateTime? placedAt,
  }) => ParcelDraft(
    id: id ?? ParcelId(Identifier.next()),
    status: status ?? 'sample',
    notes: notes,
    extra: extra,
    price: price,
    placedAt: placedAt,
  );

  /// The column `id`.
  final ParcelId id;

  /// The column `status`.
  final String status;

  /// The column `notes`.
  final String? notes;

  /// The column `extra`.
  final Object? extra;

  /// The column `price`.
  final Decimal? price;

  /// The column `placed_at`.
  final DateTime? placedAt;
}

Map<String, Object?> _$ParcelDraftToRow(ParcelDraft value) => {
  'id': value.id,
  'status': value.status,
  'notes': value.notes,
  'extra': value.extra,
  'price': value.price == null
      ? null
      : pgEncodeNumeric(pgLimitDecimal(value.price!, 12, 2, 'price')),
  if (value.placedAt != null) 'placed_at': pgEncodeTimestamptz(value.placedAt!),
};

/// The typed columns of [Parcel], on which a `where` writes its conditions.
final class ParcelWhere extends Where<ParcelWhere> {
  @override
  ParcelWhere fresh() => ParcelWhere();

  /// The column `id`.
  Field<ParcelWhere, ParcelId> get id =>
      equality<ParcelId>('id', (json) => json! as ParcelId);

  /// The column `status`.
  TextField<ParcelWhere, String> get status =>
      text<String>('status', (json) => json! as String);

  /// The column `notes`.
  NullableTextField<ParcelWhere, String> get notes =>
      nullableText<String>('notes', (json) => json as String?);

  /// The column `extra`.
  NullableOpaqueField<ParcelWhere> get extra => nullableOpaque('extra');

  /// The column `price`.
  NullableOrderedField<ParcelWhere, Decimal> get price =>
      nullableOrdered<Decimal>(
        'price',
        (json) => json == null ? null : pgDecodeNumeric(json),
        pgEncodeNumeric,
      );

  /// The column `placed_at`.
  OrderedField<ParcelWhere, DateTime> get placedAt =>
      ordered<DateTime>('placed_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Parcel] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class ParcelUpdate extends Updates<ParcelUpdate> {
  /// Sets the column `status`.
  ParcelUpdate status(String value) => assign('status', value);

  /// Sets the column `notes`.
  ParcelUpdate notes(String? value) => assign('notes', value);

  /// Sets the column `extra`.
  ParcelUpdate extra(Object? value) => assign('extra', value);

  /// Sets the column `price`.
  ParcelUpdate price(Decimal? value) => assign(
    'price',
    value == null
        ? null
        : pgEncodeNumeric(pgLimitDecimal(value, 12, 2, 'price')),
  );

  /// Sets the column `placed_at`.
  ParcelUpdate placedAt(DateTime value) =>
      assign('placed_at', pgEncodeTimestamptz(value));
}

/// The table `parcels`, whose rows are [Parcel], keyed by [ParcelId]
/// and written from [ParcelDraft].
final parcelTable =
    TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
      const TableSchema('parcels', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
        ColumnSchema(
          name: 'status',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
        ),
        ColumnSchema(
          name: 'notes',
          sqlType: 'text',
          catalogType: 'text',
          notNull: false,
        ),
        ColumnSchema(
          name: 'extra',
          sqlType: 'json',
          catalogType: 'json',
          notNull: false,
        ),
        ColumnSchema(
          name: 'price',
          sqlType: 'numeric(12, 2)',
          catalogType: 'numeric(12,2)',
          notNull: false,
        ),
        ColumnSchema(
          name: 'placed_at',
          sqlType: 'timestamptz',
          catalogType: 'timestamp with time zone',
          notNull: true,
          defaultSql: 'now()',
        ),
      ]),
      read: _$ParcelFromJson,
      write: _$ParcelDraftToRow,
      columns: ParcelWhere.new,
      updates: ParcelUpdate.new,
    );

/// The queries of [parcelTable] past its owner filter.
extension ParcelUnscoped
    on TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The column `region` of the key of [Item].
extension type const ItemRegion(int value) implements int {}

/// The column `number` of the key of [Item].
extension type const ItemNumber(int value) implements int {}

/// A row of `items`, declared by `items` in `lib/reactions.dart`.
final class Item implements JsonModel {
  /// The row of the given columns.
  const Item({required this.region, required this.number, this.label});

  /// The row [json] holds, as Postgres writes it.
  factory Item.fromJson(Map<String, Object?> json) => _$ItemFromJson(json);

  /// The column `region` of `items`.
  final ItemRegion region;

  /// The column `number` of `items`.
  final ItemNumber number;

  /// The column `label` of `items`.
  final String? label;

  @override
  Map<String, Object?> toJson() => _$ItemToJson(this);
}

Item _$ItemFromJson(Map<String, Object?> json) => Item(
  region: ((json['region']! as num).toInt()) as ItemRegion,
  number: ((json['number']! as num).toInt()) as ItemNumber,
  label: json['label'] as String?,
);

Map<String, Object?> _$ItemToJson(Item value) => {
  'region': value.region,
  'number': value.number,
  'label': value.label,
};

/// The values an insert or an upsert of [Item] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class ItemDraft {
  /// A row of [Item] to write.
  const ItemDraft({required this.region, required this.number, this.label});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory ItemDraft.of(Item row) =>
      ItemDraft(region: row.region, number: row.number, label: row.label);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory ItemDraft.sample({
    required ItemRegion region,
    required ItemNumber number,
    String? label,
  }) => ItemDraft(region: region, number: number, label: label);

  /// The column `region`.
  final ItemRegion region;

  /// The column `number`.
  final ItemNumber number;

  /// The column `label`.
  final String? label;
}

Map<String, Object?> _$ItemDraftToRow(ItemDraft value) => {
  'region': pgLimitInt(value.region, 32, 'region'),
  'number': pgLimitInt(value.number, 32, 'number'),
  'label': value.label,
};

/// The typed columns of [Item], on which a `where` writes its conditions.
final class ItemWhere extends Where<ItemWhere> {
  @override
  ItemWhere fresh() => ItemWhere();

  /// The column `region`.
  OrderedField<ItemWhere, ItemRegion> get region => ordered<ItemRegion>(
    'region',
    (json) => ((json! as num).toInt()) as ItemRegion,
  );

  /// The column `number`.
  OrderedField<ItemWhere, ItemNumber> get number => ordered<ItemNumber>(
    'number',
    (json) => ((json! as num).toInt()) as ItemNumber,
  );

  /// The column `label`.
  NullableTextField<ItemWhere, String> get label =>
      nullableText<String>('label', (json) => json as String?);
}

/// The values an update of [Item] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class ItemUpdate extends Updates<ItemUpdate> {
  /// Sets the column `label`.
  ItemUpdate label(String? value) => assign('label', value);
}

/// The table `items`, whose rows are [Item], keyed by [ItemRegion]
/// and written from [ItemDraft].
final itemTable =
    TableClient<
      Item,
      (ItemRegion, ItemNumber),
      ItemWhere,
      ItemUpdate,
      ItemDraft
    >(
      const TableSchema('items', [
        ColumnSchema(
          name: 'region',
          sqlType: 'integer',
          catalogType: 'integer',
          notNull: true,
          primary: true,
        ),
        ColumnSchema(
          name: 'number',
          sqlType: 'integer',
          catalogType: 'integer',
          notNull: true,
          primary: true,
        ),
        ColumnSchema(
          name: 'label',
          sqlType: 'text',
          catalogType: 'text',
          notNull: false,
        ),
      ]),
      read: _$ItemFromJson,
      write: _$ItemDraftToRow,
      columns: ItemWhere.new,
      updates: ItemUpdate.new,
      keys: ['region', 'number'],
      keyValues: (key) => [key.$1, key.$2],
    );

/// The queries of [itemTable] past its owner filter.
extension ItemUnscoped
    on
        TableClient<
          Item,
          (ItemRegion, ItemNumber),
          ItemWhere,
          ItemUpdate,
          ItemDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Item, (ItemRegion, ItemNumber), ItemWhere, ItemUpdate, ItemDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Ghost].
extension type const GhostId(String value) implements String {}

/// A row of `nowhere`, declared by `ghosts` in `lib/reactions.dart`.
final class Ghost implements JsonModel {
  /// The row of the given columns.
  const Ghost({required this.id});

  /// The row [json] holds, as Postgres writes it.
  factory Ghost.fromJson(Map<String, Object?> json) => _$GhostFromJson(json);

  /// The column `id` of `nowhere`.
  final GhostId id;

  @override
  Map<String, Object?> toJson() => _$GhostToJson(this);
}

Ghost _$GhostFromJson(Map<String, Object?> json) =>
    Ghost(id: json['id']! as GhostId);

Map<String, Object?> _$GhostToJson(Ghost value) => {'id': value.id};

/// The values an insert or an upsert of [Ghost] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class GhostDraft {
  /// A row of [Ghost] to write.
  const GhostDraft({required this.id});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory GhostDraft.of(Ghost row) => GhostDraft(id: row.id);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory GhostDraft.sample({GhostId? id}) =>
      GhostDraft(id: id ?? GhostId(Identifier.next()));

  /// The column `id`.
  final GhostId id;
}

Map<String, Object?> _$GhostDraftToRow(GhostDraft value) => {'id': value.id};

/// The typed columns of [Ghost], on which a `where` writes its conditions.
final class GhostWhere extends Where<GhostWhere> {
  @override
  GhostWhere fresh() => GhostWhere();

  /// The column `id`.
  Field<GhostWhere, GhostId> get id =>
      equality<GhostId>('id', (json) => json! as GhostId);
}

/// The values an update of [Ghost] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class GhostUpdate extends Updates<GhostUpdate> {}

/// The table `nowhere`, whose rows are [Ghost], keyed by [GhostId]
/// and written from [GhostDraft].
final ghostTable =
    TableClient<Ghost, GhostId, GhostWhere, GhostUpdate, GhostDraft>(
      const TableSchema('nowhere', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
      ]),
      read: _$GhostFromJson,
      write: _$GhostDraftToRow,
      columns: GhostWhere.new,
      updates: GhostUpdate.new,
    );

/// The queries of [ghostTable] past its owner filter.
extension GhostUnscoped
    on TableClient<Ghost, GhostId, GhostWhere, GhostUpdate, GhostDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Ghost, GhostId, GhostWhere, GhostUpdate, GhostDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Vault].
extension type const VaultId(String value) implements String {}

/// A row of `__vault__`, declared by `vaults` in `lib/reactions.dart`.
final class Vault implements JsonModel {
  /// The row of the given columns.
  const Vault({required this.id});

  /// The row [json] holds, as Postgres writes it.
  factory Vault.fromJson(Map<String, Object?> json) => _$VaultFromJson(json);

  /// The column `id` of `__vault__`.
  final VaultId id;

  @override
  Map<String, Object?> toJson() => _$VaultToJson(this);
}

Vault _$VaultFromJson(Map<String, Object?> json) =>
    Vault(id: json['id']! as VaultId);

Map<String, Object?> _$VaultToJson(Vault value) => {'id': value.id};

/// The values an insert or an upsert of [Vault] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class VaultDraft {
  /// A row of [Vault] to write.
  const VaultDraft({required this.id});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory VaultDraft.of(Vault row) => VaultDraft(id: row.id);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory VaultDraft.sample({VaultId? id}) =>
      VaultDraft(id: id ?? VaultId(Identifier.next()));

  /// The column `id`.
  final VaultId id;
}

Map<String, Object?> _$VaultDraftToRow(VaultDraft value) => {'id': value.id};

/// The typed columns of [Vault], on which a `where` writes its conditions.
final class VaultWhere extends Where<VaultWhere> {
  @override
  VaultWhere fresh() => VaultWhere();

  /// The column `id`.
  Field<VaultWhere, VaultId> get id =>
      equality<VaultId>('id', (json) => json! as VaultId);
}

/// The values an update of [Vault] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class VaultUpdate extends Updates<VaultUpdate> {}

/// The table `__vault__`, whose rows are [Vault], keyed by [VaultId]
/// and written from [VaultDraft].
final vaultTable =
    TableClient<Vault, VaultId, VaultWhere, VaultUpdate, VaultDraft>(
      const TableSchema('__vault__', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
      ]),
      read: _$VaultFromJson,
      write: _$VaultDraftToRow,
      columns: VaultWhere.new,
      updates: VaultUpdate.new,
    );

/// The queries of [vaultTable] past its owner filter.
extension VaultUnscoped
    on TableClient<Vault, VaultId, VaultWhere, VaultUpdate, VaultDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Vault, VaultId, VaultWhere, VaultUpdate, VaultDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Long].
extension type const LongId(String value) implements String {}

/// A row of `a_table_whose_name_is_too_long_for_a_trigger_function`, declared by `longs` in `lib/reactions.dart`.
final class Long implements JsonModel {
  /// The row of the given columns.
  const Long({required this.id});

  /// The row [json] holds, as Postgres writes it.
  factory Long.fromJson(Map<String, Object?> json) => _$LongFromJson(json);

  /// The column `id` of `a_table_whose_name_is_too_long_for_a_trigger_function`.
  final LongId id;

  @override
  Map<String, Object?> toJson() => _$LongToJson(this);
}

Long _$LongFromJson(Map<String, Object?> json) =>
    Long(id: json['id']! as LongId);

Map<String, Object?> _$LongToJson(Long value) => {'id': value.id};

/// The values an insert or an upsert of [Long] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class LongDraft {
  /// A row of [Long] to write.
  const LongDraft({required this.id});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory LongDraft.of(Long row) => LongDraft(id: row.id);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory LongDraft.sample({LongId? id}) =>
      LongDraft(id: id ?? LongId(Identifier.next()));

  /// The column `id`.
  final LongId id;
}

Map<String, Object?> _$LongDraftToRow(LongDraft value) => {'id': value.id};

/// The typed columns of [Long], on which a `where` writes its conditions.
final class LongWhere extends Where<LongWhere> {
  @override
  LongWhere fresh() => LongWhere();

  /// The column `id`.
  Field<LongWhere, LongId> get id =>
      equality<LongId>('id', (json) => json! as LongId);
}

/// The values an update of [Long] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class LongUpdate extends Updates<LongUpdate> {}

/// The table `a_table_whose_name_is_too_long_for_a_trigger_function`, whose rows are [Long], keyed by [LongId]
/// and written from [LongDraft].
final longTable = TableClient<Long, LongId, LongWhere, LongUpdate, LongDraft>(
  const TableSchema('a_table_whose_name_is_too_long_for_a_trigger_function', [
    ColumnSchema(
      name: 'id',
      sqlType: 'uuid',
      catalogType: 'uuid',
      notNull: true,
      primary: true,
    ),
  ]),
  read: _$LongFromJson,
  write: _$LongDraftToRow,
  columns: LongWhere.new,
  updates: LongUpdate.new,
);

/// The queries of [longTable] past its owner filter.
extension LongUnscoped
    on TableClient<Long, LongId, LongWhere, LongUpdate, LongDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Long, LongId, LongWhere, LongUpdate, LongDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Customer].
extension type const CustomerId(String value) implements String {}

/// A row of `customers`, declared by `customers` in `lib/shop.dart`.
final class Customer implements JsonModel {
  /// The row of the given columns.
  const Customer({required this.id});

  /// The row [json] holds, as Postgres writes it.
  factory Customer.fromJson(Map<String, Object?> json) =>
      _$CustomerFromJson(json);

  /// The column `id` of `customers`.
  final CustomerId id;

  @override
  Map<String, Object?> toJson() => _$CustomerToJson(this);
}

Customer _$CustomerFromJson(Map<String, Object?> json) =>
    Customer(id: json['id']! as CustomerId);

Map<String, Object?> _$CustomerToJson(Customer value) => {'id': value.id};

/// The values an insert or an upsert of [Customer] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class CustomerDraft {
  /// A row of [Customer] to write.
  const CustomerDraft({required this.id});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory CustomerDraft.of(Customer row) => CustomerDraft(id: row.id);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory CustomerDraft.sample({CustomerId? id}) =>
      CustomerDraft(id: id ?? CustomerId(Identifier.next()));

  /// The column `id`.
  final CustomerId id;
}

Map<String, Object?> _$CustomerDraftToRow(CustomerDraft value) => {
  'id': value.id,
};

/// The typed columns of [Customer], on which a `where` writes its conditions.
final class CustomerWhere extends Where<CustomerWhere> {
  @override
  CustomerWhere fresh() => CustomerWhere();

  /// The column `id`.
  Field<CustomerWhere, CustomerId> get id =>
      equality<CustomerId>('id', (json) => json! as CustomerId);
}

/// The values an update of [Customer] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class CustomerUpdate extends Updates<CustomerUpdate> {}

/// The table `customers`, whose rows are [Customer], keyed by [CustomerId]
/// and written from [CustomerDraft].
final customerTable =
    TableClient<
      Customer,
      CustomerId,
      CustomerWhere,
      CustomerUpdate,
      CustomerDraft
    >(
      const TableSchema('customers', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
      ]),
      read: _$CustomerFromJson,
      write: _$CustomerDraftToRow,
      columns: CustomerWhere.new,
      updates: CustomerUpdate.new,
    );

/// The queries of [customerTable] past its owner filter.
extension CustomerUnscoped
    on
        TableClient<
          Customer,
          CustomerId,
          CustomerWhere,
          CustomerUpdate,
          CustomerDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Customer,
    CustomerId,
    CustomerWhere,
    CustomerUpdate,
    CustomerDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Order].
extension type const OrderId(String value) implements String {}

/// A row of `orders`, declared by `orders` in `lib/shop.dart`.
final class Order implements JsonModel {
  /// The row of the given columns.
  const Order({
    required this.id,
    required this.ownerId,
    required this.status,
    required this.total,
    required this.createdAt,
    this.note,
    this.extra,
    this.apiToken,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Order.fromJson(Map<String, Object?> json) => _$OrderFromJson(json);

  /// The column `id` of `orders`.
  final OrderId id;

  /// The column `owner_id` of `orders`.
  final CustomerId ownerId;

  /// The column `status` of `orders`.
  final String status;

  /// The column `total` of `orders`.
  final int total;

  /// The column `note` of `orders`.
  final String? note;

  /// The column `extra` of `orders`.
  final Map<String, Object?>? extra;

  /// The column `api_token` of `orders`.
  final String? apiToken;

  /// The column `created_at` of `orders`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$OrderToJson(this);
}

Order _$OrderFromJson(Map<String, Object?> json) => Order(
  id: json['id']! as OrderId,
  ownerId: json['owner_id']! as CustomerId,
  status: json['status']! as String,
  total: (json['total']! as num).toInt(),
  note: json['note'] as String?,
  extra: json['extra'] as Map<String, Object?>?,
  apiToken: json['api_token'] == null
      ? null
      : pgDecrypt(json['api_token'], 'orders.api_token'),
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$OrderToJson(Order value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'status': value.status,
  'total': value.total,
  'note': value.note,
  'extra': value.extra,
  'api_token': value.apiToken,
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [Order] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class OrderDraft {
  /// A row of [Order] to write.
  const OrderDraft({
    required this.id,
    required this.status,
    required this.total,
    this.ownerId,
    this.note,
    this.extra,
    this.apiToken,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory OrderDraft.of(Order row) => OrderDraft(
    id: row.id,
    ownerId: row.ownerId,
    status: row.status,
    total: row.total,
    note: row.note,
    extra: row.extra,
    apiToken: row.apiToken,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory OrderDraft.sample({
    OrderId? id,
    CustomerId? ownerId,
    String? status,
    int? total,
    String? note,
    Map<String, Object?>? extra,
    String? apiToken,
    DateTime? createdAt,
  }) => OrderDraft(
    id: id ?? OrderId(Identifier.next()),
    ownerId: ownerId,
    status: status ?? 'sample',
    total: total ?? 0,
    note: note,
    extra: extra,
    apiToken: apiToken,
    createdAt: createdAt,
  );

  /// The column `id`.
  final OrderId id;

  /// The column `owner_id`.
  final CustomerId? ownerId;

  /// The column `status`.
  final String status;

  /// The column `total`.
  final int total;

  /// The column `note`.
  final String? note;

  /// The column `extra`.
  final Map<String, Object?>? extra;

  /// The column `api_token`.
  final String? apiToken;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$OrderDraftToRow(OrderDraft value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'status': value.status,
  'total': pgCheckRange(pgLimitInt(value.total, 32, 'total'), 0, null, 'total'),
  'note': value.note,
  'extra': value.extra,
  'api_token': value.apiToken == null
      ? null
      : pgEncrypt(value.apiToken!, 'orders.api_token'),
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [Order], on which a `where` writes its conditions.
final class OrderWhere extends Where<OrderWhere> {
  @override
  OrderWhere fresh() => OrderWhere();

  /// The column `id`.
  Field<OrderWhere, OrderId> get id =>
      equality<OrderId>('id', (json) => json! as OrderId);

  /// The column `owner_id`.
  Field<OrderWhere, CustomerId> get ownerId =>
      equality<CustomerId>('owner_id', (json) => json! as CustomerId);

  /// The column `status`.
  TextField<OrderWhere, String> get status =>
      text<String>('status', (json) => json! as String);

  /// The column `total`.
  OrderedField<OrderWhere, int> get total =>
      ordered<int>('total', (json) => (json! as num).toInt());

  /// The column `note`.
  NullableTextField<OrderWhere, String> get note =>
      nullableText<String>('note', (json) => json as String?);

  /// The column `extra`.
  NullableJsonField<OrderWhere, Map<String, Object?>> get extra =>
      nullableJson<Map<String, Object?>>(
        'extra',
        (json) => json as Map<String, Object?>?,
      );

  /// The column `api_token`.
  NullableOpaqueField<OrderWhere> get apiToken => nullableOpaque('api_token');

  /// The column `created_at`.
  OrderedField<OrderWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Order] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class OrderUpdate extends Updates<OrderUpdate> {
  /// Sets the column `status`.
  OrderUpdate status(String value) => assign('status', value);

  /// Sets the column `total`.
  OrderUpdate total(int value) => assign(
    'total',
    pgCheckRange(pgLimitInt(value, 32, 'total'), 0, null, 'total'),
  );

  /// Adds [by] to the column `total` in the database, `total + by`, which
  /// reads no value first and so loses no change made meanwhile.
  OrderUpdate incrementTotal(int by) => increase('total', by);

  /// Sets the column `note`.
  OrderUpdate note(String? value) => assign('note', value);

  /// Sets the column `extra`.
  OrderUpdate extra(Map<String, Object?>? value) => assign('extra', value);

  /// Sets the column `api_token`.
  OrderUpdate apiToken(String? value) => assign(
    'api_token',
    value == null ? null : pgEncrypt(value, 'orders.api_token'),
  );

  /// Sets the column `created_at`.
  OrderUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `orders`, whose rows are [Order], keyed by [OrderId]
/// and written from [OrderDraft].
final orderTable =
    TableClient<Order, OrderId, OrderWhere, OrderUpdate, OrderDraft>(
      const TableSchema(
        'orders',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'owner_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'customers',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'status',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            indexed: true,
          ),
          ColumnSchema(
            name: 'total',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
            check: 'total >= 0',
          ),
          ColumnSchema(
            name: 'note',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'extra',
            sqlType: 'jsonb',
            catalogType: 'jsonb',
            notNull: false,
          ),
          ColumnSchema(
            name: 'api_token',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            encrypted: true,
          ),
          ColumnSchema(
            name: 'created_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
        ],

        owner: 'owner_id',
        indexes: [
          IndexSchema([('owner_id', false), ('created_at', true)]),
          IndexSchema(
            [('owner_id', false), ('note', false)],
            unique: true,
            where: '"note" IS NOT NULL',
          ),
        ],

        audited: true,
        auditKeep: Duration(seconds: 31536000),
      ),
      read: _$OrderFromJson,
      write: _$OrderDraftToRow,
      columns: OrderWhere.new,
      updates: OrderUpdate.new,

      owner: 'owner_id',
    );

/// The queries of [orderTable] past its owner filter.
extension OrderUnscoped
    on TableClient<Order, OrderId, OrderWhere, OrderUpdate, OrderDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Order, OrderId, OrderWhere, OrderUpdate, OrderDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [orderTable] to another owner.
extension OrderTransfer on FilteredQuery<Order, OrderWhere, OrderUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The history of the rows of [orderTable].
extension OrderHistory
    on TableClient<Order, OrderId, OrderWhere, OrderUpdate, OrderDraft> {
  /// The last 1000 changes of the row whose key is [key], newest first.
  ///
  /// The history holds the changes of every owner, so [system] proves the
  /// caller may read them.
  Future<List<AuditEntry>> history(OrderId key, System system) =>
      DatabaseCapability.history(system, schema.name, key);
}

/// The rows of [orderTable] that reference a row of [customerTable]
/// through `owner_id`, read with it by `include`.
extension OrderOfCustomer on CustomerWhere {
  /// The rows of [orderTable] whose `owner_id` names this row.
  HasMany<CustomerWhere, Customer, Order, OrderWhere, Order> get orders =>
      HasMany.of(orderTable, 'owner_id', 'id', this);
}

/// The row of [customerTable] that a row of [orderTable] names in
/// `owner_id`, read with it by `include`.
extension OrderOwnerIdRow on OrderWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<OrderWhere, Order, Customer, CustomerWhere, Customer> get owner =>
      BelongsTo.of(customerTable, 'owner_id', 'id', this);
}

/// The identifier of a row of [Note].
extension type const NoteId(String value) implements String {}

/// A row of `notes`, declared by `notes` in `lib/shop.dart`.
final class Note implements JsonModel {
  /// The row of the given columns.
  const Note({
    required this.id,
    required this.body,
    required this.version,
    required this.changedAt,
    this.orderId,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Note.fromJson(Map<String, Object?> json) => _$NoteFromJson(json);

  /// The column `id` of `notes`.
  final NoteId id;

  /// The column `body` of `notes`.
  final String body;

  /// The column `order_id` of `notes`.
  final OrderId? orderId;

  /// The column `version` of `notes`.
  final int version;

  /// The column `changed_at` of `notes`.
  final DateTime changedAt;

  @override
  Map<String, Object?> toJson() => _$NoteToJson(this);
}

Note _$NoteFromJson(Map<String, Object?> json) => Note(
  id: json['id']! as NoteId,
  body: json['body']! as String,
  orderId: json['order_id'] as OrderId?,
  version: (json['version']! as num).toInt(),
  changedAt: pgDecodeTimestamptz(json['changed_at']),
);

Map<String, Object?> _$NoteToJson(Note value) => {
  'id': value.id,
  'body': value.body,
  'order_id': value.orderId,
  'version': value.version,
  'changed_at': pgEncodeTimestamptz(value.changedAt),
};

/// The values an insert or an upsert of [Note] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class NoteDraft {
  /// A row of [Note] to write.
  const NoteDraft({required this.id, required this.body, this.orderId});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory NoteDraft.of(Note row) =>
      NoteDraft(id: row.id, body: row.body, orderId: row.orderId);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory NoteDraft.sample({NoteId? id, String? body, OrderId? orderId}) =>
      NoteDraft(
        id: id ?? NoteId(Identifier.next()),
        body: body ?? 'sample',
        orderId: orderId,
      );

  /// The column `id`.
  final NoteId id;

  /// The column `body`.
  final String body;

  /// The column `order_id`.
  final OrderId? orderId;
}

Map<String, Object?> _$NoteDraftToRow(NoteDraft value) => {
  'id': value.id,
  'body': value.body,
  'order_id': value.orderId,
};

/// The typed columns of [Note], on which a `where` writes its conditions.
final class NoteWhere extends Where<NoteWhere> {
  @override
  NoteWhere fresh() => NoteWhere();

  /// The column `id`.
  Field<NoteWhere, NoteId> get id =>
      equality<NoteId>('id', (json) => json! as NoteId);

  /// The column `body`.
  TextField<NoteWhere, String> get body =>
      text<String>('body', (json) => json! as String);

  /// The column `order_id`.
  NullableField<NoteWhere, OrderId> get orderId =>
      nullableEquality<OrderId>('order_id', (json) => json as OrderId?);

  /// The column `version`.
  OrderedField<NoteWhere, int> get version =>
      ordered<int>('version', (json) => (json! as num).toInt());

  /// The column `changed_at`.
  OrderedField<NoteWhere, DateTime> get changedAt =>
      ordered<DateTime>('changed_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Note] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class NoteUpdate extends Updates<NoteUpdate> {
  /// Sets the column `body`.
  NoteUpdate body(String value) => assign('body', value);

  /// Sets the column `order_id`.
  NoteUpdate orderId(OrderId? value) => assign('order_id', value);
}

/// The table `notes`, whose rows are [Note], keyed by [NoteId]
/// and written from [NoteDraft].
final noteTable = TableClient<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft>(
  const TableSchema(
    'notes',
    [
      ColumnSchema(
        name: 'id',
        sqlType: 'uuid',
        catalogType: 'uuid',
        notNull: true,
        primary: true,
      ),
      ColumnSchema(
        name: 'body',
        sqlType: 'text',
        catalogType: 'text',
        notNull: true,
        unique: true,
      ),
      ColumnSchema(
        name: 'order_id',
        sqlType: 'uuid',
        catalogType: 'uuid',
        notNull: false,
        references: ForeignKey('orders', 'id', onDelete: OnChange.cascade),
      ),
      ColumnSchema(
        name: 'version',
        sqlType: 'integer',
        catalogType: 'integer',
        notNull: true,
        defaultSql: '1',
      ),
      ColumnSchema(
        name: 'changed_at',
        sqlType: 'timestamptz',
        catalogType: 'timestamp with time zone',
        notNull: true,
        defaultSql: 'now()',
      ),
    ],

    version: 'version',
    changedAt: 'changed_at',
  ),
  read: _$NoteFromJson,
  write: _$NoteDraftToRow,
  columns: NoteWhere.new,
  updates: NoteUpdate.new,
);

/// The queries of [noteTable] past its owner filter.
extension NoteUnscoped
    on TableClient<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The writes of [noteTable] refused when the row changed since it was read.
extension NoteVersions
    on TableClient<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> {
  /// Sets the values [values] writes on the row [row] was read from, and
  /// answers it as stored; a `conflict` failure when the row changed or was
  /// deleted since, so that a write never erases another it did not see.
  Future<WriteResult<Note>> updateIfUnchanged(
    Note row,
    NoteUpdate Function(NoteUpdate o) values,
  ) =>
      // ignore: invalid_use_of_internal_member
      session.updateIfUnchanged(row.id, row.version, values);

  /// Deletes the row [row] was read from; a `conflict` failure when it
  /// changed or was deleted since.
  Future<WriteResult<void>> deleteIfUnchanged(Note row) =>
      // ignore: invalid_use_of_internal_member
      session.deleteIfUnchanged(row.id, row.version);
}

/// The writes of a session of [noteTable] refused when the row changed since
/// it was read.
extension NoteSessionVersions
    on TableSession<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> {
  /// Sets the values [values] writes on the row [row] was read from, and
  /// answers it as stored; a `conflict` failure when the row changed or was
  /// deleted since, so that a write never erases another it did not see.
  Future<WriteResult<Note>> updateIfUnchanged(
    Note row,
    NoteUpdate Function(NoteUpdate o) values,
  ) =>
      // ignore: invalid_use_of_internal_member
      this.updateIfUnchanged(row.id, row.version, values);

  /// Deletes the row [row] was read from; a `conflict` failure when it
  /// changed or was deleted since.
  Future<WriteResult<void>> deleteIfUnchanged(Note row) =>
      // ignore: invalid_use_of_internal_member
      this.deleteIfUnchanged(row.id, row.version);
}

/// The lookups of [noteTable] by its unique columns.
extension NoteTableLookups
    on TableClient<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> {
  /// The row whose `body` is [body], or null; the column is unique,
  /// so there is at most one.
  Future<Note?> findByBody(String body) => where((o) => o.body.eq(body)).one();

  /// Writes [value], replacing the row whose `body` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Note>> upsertByBody(NoteDraft value) =>
      // ignore: invalid_use_of_internal_member
      session.upsertOn('body', value);
}

/// The lookups of a session of [noteTable] by its unique columns.
extension NoteSessionLookups
    on TableSession<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft> {
  /// The row whose `body` is [body], or null; the column is unique,
  /// so there is at most one.
  Future<Note?> findByBody(String body) => where((o) => o.body.eq(body)).one();

  /// Writes [value], replacing the row whose `body` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Note>> upsertByBody(NoteDraft value) =>
      // ignore: invalid_use_of_internal_member
      upsertOn('body', value);
}

/// The rows of [noteTable] that reference a row of [orderTable]
/// through `order_id`, read with it by `include`.
extension NoteOfOrder on OrderWhere {
  /// The rows of [noteTable] whose `order_id` names this row.
  HasMany<OrderWhere, Order, Note, NoteWhere, Note> get notes =>
      HasMany.of(noteTable, 'order_id', 'id', this);
}

/// The row of [orderTable] that a row of [noteTable] names in
/// `order_id`, read with it by `include`.
extension NoteOrderIdRow on NoteWhere {
  /// The row of [orderTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<NoteWhere, Note, Order, OrderWhere, Order> get order =>
      BelongsTo.of(orderTable, 'order_id', 'id', this);
}

/// The identifier of a row of [OrderLine].
extension type const OrderLineId(String value) implements String {}

/// A row of `order_lines`, declared by `orderLines` in `lib/shop.dart`.
final class OrderLine implements JsonModel {
  /// The row of the given columns.
  const OrderLine({
    required this.id,
    required this.ownerId,
    required this.orderId,
    required this.quantity,
  });

  /// The row [json] holds, as Postgres writes it.
  factory OrderLine.fromJson(Map<String, Object?> json) =>
      _$OrderLineFromJson(json);

  /// The column `id` of `order_lines`.
  final OrderLineId id;

  /// The column `owner_id` of `order_lines`.
  final CustomerId ownerId;

  /// The column `order_id` of `order_lines`.
  final OrderId orderId;

  /// The column `quantity` of `order_lines`.
  final int quantity;

  @override
  Map<String, Object?> toJson() => _$OrderLineToJson(this);
}

OrderLine _$OrderLineFromJson(Map<String, Object?> json) => OrderLine(
  id: json['id']! as OrderLineId,
  ownerId: json['owner_id']! as CustomerId,
  orderId: json['order_id']! as OrderId,
  quantity: (json['quantity']! as num).toInt(),
);

Map<String, Object?> _$OrderLineToJson(OrderLine value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'order_id': value.orderId,
  'quantity': value.quantity,
};

/// The values an insert or an upsert of [OrderLine] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class OrderLineDraft {
  /// A row of [OrderLine] to write.
  const OrderLineDraft({
    required this.id,
    required this.orderId,
    required this.quantity,
    this.ownerId,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory OrderLineDraft.of(OrderLine row) => OrderLineDraft(
    id: row.id,
    ownerId: row.ownerId,
    orderId: row.orderId,
    quantity: row.quantity,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory OrderLineDraft.sample({
    required OrderId orderId,
    OrderLineId? id,
    CustomerId? ownerId,
    int? quantity,
  }) => OrderLineDraft(
    id: id ?? OrderLineId(Identifier.next()),
    ownerId: ownerId,
    orderId: orderId,
    quantity: quantity ?? 0,
  );

  /// The column `id`.
  final OrderLineId id;

  /// The column `owner_id`.
  final CustomerId? ownerId;

  /// The column `order_id`.
  final OrderId orderId;

  /// The column `quantity`.
  final int quantity;
}

Map<String, Object?> _$OrderLineDraftToRow(OrderLineDraft value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'order_id': value.orderId,
  'quantity': pgLimitInt(value.quantity, 32, 'quantity'),
};

/// The typed columns of [OrderLine], on which a `where` writes its conditions.
final class OrderLineWhere extends Where<OrderLineWhere> {
  @override
  OrderLineWhere fresh() => OrderLineWhere();

  /// The column `id`.
  Field<OrderLineWhere, OrderLineId> get id =>
      equality<OrderLineId>('id', (json) => json! as OrderLineId);

  /// The column `owner_id`.
  Field<OrderLineWhere, CustomerId> get ownerId =>
      equality<CustomerId>('owner_id', (json) => json! as CustomerId);

  /// The column `order_id`.
  Field<OrderLineWhere, OrderId> get orderId =>
      equality<OrderId>('order_id', (json) => json! as OrderId);

  /// The column `quantity`.
  OrderedField<OrderLineWhere, int> get quantity =>
      ordered<int>('quantity', (json) => (json! as num).toInt());
}

/// The values an update of [OrderLine] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class OrderLineUpdate extends Updates<OrderLineUpdate> {
  /// Sets the column `order_id`.
  OrderLineUpdate orderId(OrderId value) => assign('order_id', value);

  /// Sets the column `quantity`.
  OrderLineUpdate quantity(int value) =>
      assign('quantity', pgLimitInt(value, 32, 'quantity'));

  /// Adds [by] to the column `quantity` in the database, `quantity + by`, which
  /// reads no value first and so loses no change made meanwhile.
  OrderLineUpdate incrementQuantity(int by) => increase('quantity', by);
}

/// The table `order_lines`, whose rows are [OrderLine], keyed by [OrderLineId]
/// and written from [OrderLineDraft].
final orderLineTable =
    TableClient<
      OrderLine,
      OrderLineId,
      OrderLineWhere,
      OrderLineUpdate,
      OrderLineDraft
    >(
      const TableSchema('order_lines', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
        ColumnSchema(
          name: 'owner_id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          references: ForeignKey('customers', 'id', onDelete: OnChange.cascade),
        ),
        ColumnSchema(
          name: 'order_id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          references: ForeignKey('orders', 'id', onDelete: OnChange.cascade),
        ),
        ColumnSchema(
          name: 'quantity',
          sqlType: 'integer',
          catalogType: 'integer',
          notNull: true,
        ),
      ], owner: 'owner_id'),
      read: _$OrderLineFromJson,
      write: _$OrderLineDraftToRow,
      columns: OrderLineWhere.new,
      updates: OrderLineUpdate.new,

      owner: 'owner_id',
    );

/// The queries of [orderLineTable] past its owner filter.
extension OrderLineUnscoped
    on
        TableClient<
          OrderLine,
          OrderLineId,
          OrderLineWhere,
          OrderLineUpdate,
          OrderLineDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    OrderLine,
    OrderLineId,
    OrderLineWhere,
    OrderLineUpdate,
    OrderLineDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [orderLineTable] to another owner.
extension OrderLineTransfer
    on FilteredQuery<OrderLine, OrderLineWhere, OrderLineUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The rows of [orderLineTable] that reference a row of [customerTable]
/// through `owner_id`, read with it by `include`.
extension OrderLineOfCustomer on CustomerWhere {
  /// The rows of [orderLineTable] whose `owner_id` names this row.
  HasMany<CustomerWhere, Customer, OrderLine, OrderLineWhere, OrderLine>
  get orderLines => HasMany.of(orderLineTable, 'owner_id', 'id', this);
}

/// The row of [customerTable] that a row of [orderLineTable] names in
/// `owner_id`, read with it by `include`.
extension OrderLineOwnerIdRow on OrderLineWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<OrderLineWhere, OrderLine, Customer, CustomerWhere, Customer>
  get owner => BelongsTo.of(customerTable, 'owner_id', 'id', this);
}

/// The rows of [orderLineTable] that reference a row of [orderTable]
/// through `order_id`, read with it by `include`.
extension OrderLineOfOrder on OrderWhere {
  /// The rows of [orderLineTable] whose `order_id` names this row.
  HasMany<OrderWhere, Order, OrderLine, OrderLineWhere, OrderLine>
  get orderLines => HasMany.of(orderLineTable, 'order_id', 'id', this);
}

/// The row of [orderTable] that a row of [orderLineTable] names in
/// `order_id`, read with it by `include`.
extension OrderLineOrderIdRow on OrderLineWhere {
  /// The row of [orderTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<OrderLineWhere, OrderLine, Order, OrderWhere, Order> get order =>
      BelongsTo.of(orderTable, 'order_id', 'id', this);
}

/// The identifier of a row of [Team].
extension type const TeamId(String value) implements String {}

/// A row of `teams`, declared by `teams` in `lib/shop.dart`.
final class Team implements JsonModel {
  /// The row of the given columns.
  const Team({required this.id, this.deletedAt});

  /// The row [json] holds, as Postgres writes it.
  factory Team.fromJson(Map<String, Object?> json) => _$TeamFromJson(json);

  /// The column `id` of `teams`.
  final TeamId id;

  /// The column `deleted_at` of `teams`.
  final DateTime? deletedAt;

  @override
  Map<String, Object?> toJson() => _$TeamToJson(this);
}

Team _$TeamFromJson(Map<String, Object?> json) => Team(
  id: json['id']! as TeamId,
  deletedAt: json['deleted_at'] == null
      ? null
      : pgDecodeTimestamptz(json['deleted_at']),
);

Map<String, Object?> _$TeamToJson(Team value) => {
  'id': value.id,
  'deleted_at': value.deletedAt == null
      ? null
      : pgEncodeTimestamptz(value.deletedAt!),
};

/// The values an insert or an upsert of [Team] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class TeamDraft {
  /// A row of [Team] to write.
  const TeamDraft({required this.id});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory TeamDraft.of(Team row) => TeamDraft(id: row.id);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory TeamDraft.sample({TeamId? id}) =>
      TeamDraft(id: id ?? TeamId(Identifier.next()));

  /// The column `id`.
  final TeamId id;
}

Map<String, Object?> _$TeamDraftToRow(TeamDraft value) => {'id': value.id};

/// The typed columns of [Team], on which a `where` writes its conditions.
final class TeamWhere extends Where<TeamWhere> {
  @override
  TeamWhere fresh() => TeamWhere();

  /// The column `id`.
  Field<TeamWhere, TeamId> get id =>
      equality<TeamId>('id', (json) => json! as TeamId);

  /// The column `deleted_at`.
  NullableOrderedField<TeamWhere, DateTime> get deletedAt =>
      nullableOrdered<DateTime>(
        'deleted_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );
}

/// The values an update of [Team] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class TeamUpdate extends Updates<TeamUpdate> {}

/// The table `teams`, whose rows are [Team], keyed by [TeamId]
/// and written from [TeamDraft].
final teamTable = TableClient<Team, TeamId, TeamWhere, TeamUpdate, TeamDraft>(
  const TableSchema(
    'teams',
    [
      ColumnSchema(
        name: 'id',
        sqlType: 'uuid',
        catalogType: 'uuid',
        notNull: true,
        primary: true,
      ),
      ColumnSchema(
        name: 'deleted_at',
        sqlType: 'timestamptz',
        catalogType: 'timestamp with time zone',
        notNull: false,
      ),
    ],

    deletedAt: 'deleted_at',

    expiry: ('deleted_at', Duration(seconds: 2592000)),
  ),
  read: _$TeamFromJson,
  write: _$TeamDraftToRow,
  columns: TeamWhere.new,
  updates: TeamUpdate.new,
);

/// The queries of [teamTable] past its owner filter.
extension TeamUnscoped
    on TableClient<Team, TeamId, TeamWhere, TeamUpdate, TeamDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Team, TeamId, TeamWhere, TeamUpdate, TeamDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [TeamMember].
extension type const TeamMemberId(String value) implements String {}

/// A row of `team_members`, declared by `teamMembers` in `lib/shop.dart`.
final class TeamMember implements JsonModel {
  /// The row of the given columns.
  const TeamMember({
    required this.id,
    required this.customerId,
    required this.teamId,
    required this.role,
    this.deletedAt,
  });

  /// The row [json] holds, as Postgres writes it.
  factory TeamMember.fromJson(Map<String, Object?> json) =>
      _$TeamMemberFromJson(json);

  /// The column `id` of `team_members`.
  final TeamMemberId id;

  /// The column `customer_id` of `team_members`.
  final CustomerId customerId;

  /// The column `team_id` of `team_members`.
  final TeamId teamId;

  /// The column `role` of `team_members`.
  final TeamRole role;

  /// The column `deleted_at` of `team_members`.
  final DateTime? deletedAt;

  @override
  Map<String, Object?> toJson() => _$TeamMemberToJson(this);
}

TeamMember _$TeamMemberFromJson(Map<String, Object?> json) => TeamMember(
  id: json['id']! as TeamMemberId,
  customerId: json['customer_id']! as CustomerId,
  teamId: json['team_id']! as TeamId,
  role: TeamRole.values.byName(json['role']! as String),
  deletedAt: json['deleted_at'] == null
      ? null
      : pgDecodeTimestamptz(json['deleted_at']),
);

Map<String, Object?> _$TeamMemberToJson(TeamMember value) => {
  'id': value.id,
  'customer_id': value.customerId,
  'team_id': value.teamId,
  'role': value.role.name,
  'deleted_at': value.deletedAt == null
      ? null
      : pgEncodeTimestamptz(value.deletedAt!),
};

/// The values an insert or an upsert of [TeamMember] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class TeamMemberDraft {
  /// A row of [TeamMember] to write.
  const TeamMemberDraft({
    required this.id,
    required this.teamId,
    this.customerId,
    this.role,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory TeamMemberDraft.of(TeamMember row) => TeamMemberDraft(
    id: row.id,
    customerId: row.customerId,
    teamId: row.teamId,
    role: row.role,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory TeamMemberDraft.sample({
    required TeamId teamId,
    TeamMemberId? id,
    CustomerId? customerId,
    TeamRole? role,
  }) => TeamMemberDraft(
    id: id ?? TeamMemberId(Identifier.next()),
    customerId: customerId,
    teamId: teamId,
    role: role,
  );

  /// The column `id`.
  final TeamMemberId id;

  /// The column `customer_id`.
  final CustomerId? customerId;

  /// The column `team_id`.
  final TeamId teamId;

  /// The column `role`.
  final TeamRole? role;
}

Map<String, Object?> _$TeamMemberDraftToRow(TeamMemberDraft value) => {
  'id': value.id,
  'customer_id': value.customerId,
  'team_id': value.teamId,
  if (value.role != null) 'role': value.role!.name,
};

/// The typed columns of [TeamMember], on which a `where` writes its conditions.
final class TeamMemberWhere extends Where<TeamMemberWhere> {
  @override
  TeamMemberWhere fresh() => TeamMemberWhere();

  /// The column `id`.
  Field<TeamMemberWhere, TeamMemberId> get id =>
      equality<TeamMemberId>('id', (json) => json! as TeamMemberId);

  /// The column `customer_id`.
  Field<TeamMemberWhere, CustomerId> get customerId =>
      equality<CustomerId>('customer_id', (json) => json! as CustomerId);

  /// The column `team_id`.
  Field<TeamMemberWhere, TeamId> get teamId =>
      equality<TeamId>('team_id', (json) => json! as TeamId);

  /// The column `role`.
  Field<TeamMemberWhere, TeamRole> get role => equality<TeamRole>(
    'role',
    (json) => TeamRole.values.byName(json! as String),
    (value) => value.name,
  );

  /// The column `deleted_at`.
  NullableOrderedField<TeamMemberWhere, DateTime> get deletedAt =>
      nullableOrdered<DateTime>(
        'deleted_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );
}

/// The values an update of [TeamMember] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class TeamMemberUpdate extends Updates<TeamMemberUpdate> {
  /// Sets the column `team_id`.
  TeamMemberUpdate teamId(TeamId value) => assign('team_id', value);

  /// Sets the column `role`.
  TeamMemberUpdate role(TeamRole value) => assign('role', value.name);
}

/// The table `team_members`, whose rows are [TeamMember], keyed by [TeamMemberId]
/// and written from [TeamMemberDraft].
final teamMemberTable =
    TableClient<
      TeamMember,
      TeamMemberId,
      TeamMemberWhere,
      TeamMemberUpdate,
      TeamMemberDraft
    >(
      const TableSchema(
        'team_members',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'customer_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'customers',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'team_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'teams',
              'id',
              onDelete: OnChange.cascade,
              parentDeletedAt: 'deleted_at',
            ),
          ),
          ColumnSchema(
            name: 'role',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            defaultSql: "'editor'",
            check: "role IN ('viewer', 'editor')",
          ),
          ColumnSchema(
            name: 'deleted_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: false,
          ),
        ],

        owner: 'customer_id',
        deletedAt: 'deleted_at',
      ),
      read: _$TeamMemberFromJson,
      write: _$TeamMemberDraftToRow,
      columns: TeamMemberWhere.new,
      updates: TeamMemberUpdate.new,

      owner: 'customer_id',
    );

/// The queries of [teamMemberTable] past its owner filter.
extension TeamMemberUnscoped
    on
        TableClient<
          TeamMember,
          TeamMemberId,
          TeamMemberWhere,
          TeamMemberUpdate,
          TeamMemberDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    TeamMember,
    TeamMemberId,
    TeamMemberWhere,
    TeamMemberUpdate,
    TeamMemberDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [teamMemberTable] to another owner.
extension TeamMemberTransfer
    on FilteredQuery<TeamMember, TeamMemberWhere, TeamMemberUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The rows of [teamMemberTable] that reference a row of [customerTable]
/// through `customer_id`, read with it by `include`.
extension TeamMemberOfCustomer on CustomerWhere {
  /// The rows of [teamMemberTable] whose `customer_id` names this row.
  HasMany<CustomerWhere, Customer, TeamMember, TeamMemberWhere, TeamMember>
  get teamMembers => HasMany.of(teamMemberTable, 'customer_id', 'id', this);
}

/// The row of [customerTable] that a row of [teamMemberTable] names in
/// `customer_id`, read with it by `include`.
extension TeamMemberCustomerIdRow on TeamMemberWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<TeamMemberWhere, TeamMember, Customer, CustomerWhere, Customer>
  get customer => BelongsTo.of(customerTable, 'customer_id', 'id', this);
}

/// The rows of [teamMemberTable] that reference a row of [teamTable]
/// through `team_id`, read with it by `include`.
extension TeamMemberOfTeam on TeamWhere {
  /// The rows of [teamMemberTable] whose `team_id` names this row.
  HasMany<TeamWhere, Team, TeamMember, TeamMemberWhere, TeamMember>
  get teamMembers => HasMany.of(teamMemberTable, 'team_id', 'id', this);
}

/// The row of [teamTable] that a row of [teamMemberTable] names in
/// `team_id`, read with it by `include`.
extension TeamMemberTeamIdRow on TeamMemberWhere {
  /// The row of [teamTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<TeamMemberWhere, TeamMember, Team, TeamWhere, Team> get team =>
      BelongsTo.of(teamTable, 'team_id', 'id', this);
}

/// The identifier of a row of [Document].
extension type const DocumentId(String value) implements String {}

/// A row of `documents`, declared by `documents` in `lib/shop.dart`.
final class Document implements JsonModel {
  /// The row of the given columns.
  const Document({
    required this.id,
    required this.teamId,
    required this.title,
    this.deletedAt,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Document.fromJson(Map<String, Object?> json) =>
      _$DocumentFromJson(json);

  /// The column `id` of `documents`.
  final DocumentId id;

  /// The column `team_id` of `documents`.
  final TeamId teamId;

  /// The column `title` of `documents`.
  final String title;

  /// The column `deleted_at` of `documents`.
  final DateTime? deletedAt;

  @override
  Map<String, Object?> toJson() => _$DocumentToJson(this);
}

Document _$DocumentFromJson(Map<String, Object?> json) => Document(
  id: json['id']! as DocumentId,
  teamId: json['team_id']! as TeamId,
  title: json['title']! as String,
  deletedAt: json['deleted_at'] == null
      ? null
      : pgDecodeTimestamptz(json['deleted_at']),
);

Map<String, Object?> _$DocumentToJson(Document value) => {
  'id': value.id,
  'team_id': value.teamId,
  'title': value.title,
  'deleted_at': value.deletedAt == null
      ? null
      : pgEncodeTimestamptz(value.deletedAt!),
};

/// The values an insert or an upsert of [Document] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class DocumentDraft {
  /// A row of [Document] to write.
  const DocumentDraft({
    required this.id,
    required this.teamId,
    required this.title,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory DocumentDraft.of(Document row) =>
      DocumentDraft(id: row.id, teamId: row.teamId, title: row.title);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory DocumentDraft.sample({
    required TeamId teamId,
    DocumentId? id,
    String? title,
  }) => DocumentDraft(
    id: id ?? DocumentId(Identifier.next()),
    teamId: teamId,
    title: title ?? 'sample',
  );

  /// The column `id`.
  final DocumentId id;

  /// The column `team_id`.
  final TeamId teamId;

  /// The column `title`.
  final String title;
}

Map<String, Object?> _$DocumentDraftToRow(DocumentDraft value) => {
  'id': value.id,
  'team_id': value.teamId,
  'title': value.title,
};

/// The typed columns of [Document], on which a `where` writes its conditions.
final class DocumentWhere extends Where<DocumentWhere> {
  @override
  DocumentWhere fresh() => DocumentWhere();

  /// The column `id`.
  Field<DocumentWhere, DocumentId> get id =>
      equality<DocumentId>('id', (json) => json! as DocumentId);

  /// The column `team_id`.
  Field<DocumentWhere, TeamId> get teamId =>
      equality<TeamId>('team_id', (json) => json! as TeamId);

  /// The column `title`.
  TextField<DocumentWhere, String> get title =>
      text<String>('title', (json) => json! as String);

  /// The column `deleted_at`.
  NullableOrderedField<DocumentWhere, DateTime> get deletedAt =>
      nullableOrdered<DateTime>(
        'deleted_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );
}

/// The values an update of [Document] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class DocumentUpdate extends Updates<DocumentUpdate> {
  /// Sets the column `title`.
  DocumentUpdate title(String value) => assign('title', value);
}

/// The table `documents`, whose rows are [Document], keyed by [DocumentId]
/// and written from [DocumentDraft].
final documentTable =
    TableClient<
      Document,
      DocumentId,
      DocumentWhere,
      DocumentUpdate,
      DocumentDraft
    >(
      const TableSchema(
        'documents',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'team_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'teams',
              'id',
              onDelete: OnChange.cascade,
              parentDeletedAt: 'deleted_at',
            ),
          ),
          ColumnSchema(
            name: 'title',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'deleted_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: false,
          ),
        ],

        members: MembershipSchema(
          column: 'team_id',
          table: 'team_members',
          group: 'team_id',
          member: 'customer_id',
          memberType: 'uuid',
          deletedAt: 'deleted_at',
          role: 'role',
          writers: ['editor'],
        ),
        deletedAt: 'deleted_at',
      ),
      read: _$DocumentFromJson,
      write: _$DocumentDraftToRow,
      columns: DocumentWhere.new,
      updates: DocumentUpdate.new,
    );

/// The queries of [documentTable] past its owner filter.
extension DocumentUnscoped
    on
        TableClient<
          Document,
          DocumentId,
          DocumentWhere,
          DocumentUpdate,
          DocumentDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Document,
    DocumentId,
    DocumentWhere,
    DocumentUpdate,
    DocumentDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [documentTable] that reference a row of [teamTable]
/// through `team_id`, read with it by `include`.
extension DocumentOfTeam on TeamWhere {
  /// The rows of [documentTable] whose `team_id` names this row.
  HasMany<TeamWhere, Team, Document, DocumentWhere, Document> get documents =>
      HasMany.of(documentTable, 'team_id', 'id', this);
}

/// The row of [teamTable] that a row of [documentTable] names in
/// `team_id`, read with it by `include`.
extension DocumentTeamIdRow on DocumentWhere {
  /// The row of [teamTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<DocumentWhere, Document, Team, TeamWhere, Team> get team =>
      BelongsTo.of(teamTable, 'team_id', 'id', this);
}

/// The identifier of a row of [Article].
extension type const ArticleId(String value) implements String {}

/// A row of `articles`, declared by `articles` in `lib/shop.dart`.
final class Article implements JsonModel {
  /// The row of the given columns.
  const Article({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.published,
    this.note,
    this.code,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Article.fromJson(Map<String, Object?> json) =>
      _$ArticleFromJson(json);

  /// The column `id` of `articles`.
  final ArticleId id;

  /// The column `owner_id` of `articles`.
  final CustomerId ownerId;

  /// The column `title` of `articles`.
  final String title;

  /// The column `published` of `articles`.
  final bool published;

  /// The column `note` of `articles`.
  final String? note;

  /// The column `code` of `articles`.
  final String? code;

  @override
  Map<String, Object?> toJson() => _$ArticleToJson(this);
}

Article _$ArticleFromJson(Map<String, Object?> json) => Article(
  id: json['id']! as ArticleId,
  ownerId: json['owner_id']! as CustomerId,
  title: json['title']! as String,
  published: json['published']! as bool,
  note: json['note'] as String?,
  code: json['code'] == null ? null : pgDecrypt(json['code'], 'articles.code'),
);

Map<String, Object?> _$ArticleToJson(Article value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'title': value.title,
  'published': value.published,
  'note': value.note,
  'code': value.code,
};

/// The values an insert or an upsert of [Article] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class ArticleDraft {
  /// A row of [Article] to write.
  const ArticleDraft({
    required this.id,
    required this.title,
    this.ownerId,
    this.published,
    this.note,
    this.code,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory ArticleDraft.of(Article row) => ArticleDraft(
    id: row.id,
    ownerId: row.ownerId,
    title: row.title,
    published: row.published,
    note: row.note,
    code: row.code,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory ArticleDraft.sample({
    ArticleId? id,
    CustomerId? ownerId,
    String? title,
    bool? published,
    String? note,
    String? code,
  }) => ArticleDraft(
    id: id ?? ArticleId(Identifier.next()),
    ownerId: ownerId,
    title: title ?? 'sample',
    published: published,
    note: note,
    code: code,
  );

  /// The column `id`.
  final ArticleId id;

  /// The column `owner_id`.
  final CustomerId? ownerId;

  /// The column `title`.
  final String title;

  /// The column `published`.
  final bool? published;

  /// The column `note`.
  final String? note;

  /// The column `code`.
  final String? code;
}

Map<String, Object?> _$ArticleDraftToRow(ArticleDraft value) => {
  'id': value.id,
  'owner_id': value.ownerId,
  'title': value.title,
  'published': ?value.published,
  'note': value.note,
  'code': value.code == null ? null : pgEncrypt(value.code!, 'articles.code'),
  'code_hash': value.code == null
      ? null
      : pgBlindIndex(value.code!, 'articles.code'),
};

/// The typed columns of [Article], on which a `where` writes its conditions.
final class ArticleWhere extends Where<ArticleWhere> {
  @override
  ArticleWhere fresh() => ArticleWhere();

  /// The column `id`.
  Field<ArticleWhere, ArticleId> get id =>
      equality<ArticleId>('id', (json) => json! as ArticleId);

  /// The column `owner_id`.
  Field<ArticleWhere, CustomerId> get ownerId =>
      equality<CustomerId>('owner_id', (json) => json! as CustomerId);

  /// The column `title`.
  TextField<ArticleWhere, String> get title =>
      text<String>('title', (json) => json! as String);

  /// The column `published`.
  Field<ArticleWhere, bool> get published =>
      equality<bool>('published', (json) => json! as bool);

  /// The column `code`, found by its blind index.
  NullableBlindField<ArticleWhere, String> get code => nullableBlind<String>(
    'code_hash',
    (value) => pgBlindIndex(value, 'articles.code'),
  );
}

/// The values an update of [Article] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class ArticleUpdate extends Updates<ArticleUpdate> {
  /// Sets the column `title`.
  ArticleUpdate title(String value) => assign('title', value);

  /// Sets the column `published`.
  // ignore: avoid_positional_boolean_parameters
  ArticleUpdate published(bool value) => assign('published', value);

  /// Sets the column `note`.
  ArticleUpdate note(String? value) => assign('note', value);

  /// Sets the column `code`, and its blind index.
  ArticleUpdate code(String? value) {
    assign('code', value == null ? null : pgEncrypt(value, 'articles.code'));
    return assign(
      'code_hash',
      value == null ? null : pgBlindIndex(value, 'articles.code'),
    );
  }
}

/// The table `articles`, whose rows are [Article], keyed by [ArticleId]
/// and written from [ArticleDraft].
final articleTable =
    TableClient<Article, ArticleId, ArticleWhere, ArticleUpdate, ArticleDraft>(
      const TableSchema(
        'articles',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'owner_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'customers',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'title',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'published',
            sqlType: 'boolean',
            catalogType: 'boolean',
            notNull: true,
            defaultSql: 'false',
          ),
          ColumnSchema(
            name: 'note',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            readers: PolicySchema(
              write: false,
              grantee: PolicyGrantee.role,
              role: 'editor',
            ),
          ),
          ColumnSchema(
            name: 'code',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            encrypted: true,
            searchIndex: 'code_hash',
          ),
          ColumnSchema(
            name: 'code_hash',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            unique: true,
          ),
        ],

        owner: 'owner_id',

        policies: [
          PolicySchema(
            write: false,
            grantee: PolicyGrantee.anyone,
            column: 'published',
            test: PolicyTest.isTrue,
          ),
          PolicySchema(
            write: true,
            grantee: PolicyGrantee.role,
            role: 'editor',
          ),
        ],
      ),
      read: _$ArticleFromJson,
      write: _$ArticleDraftToRow,
      columns: ArticleWhere.new,
      updates: ArticleUpdate.new,

      owner: 'owner_id',
    );

/// The queries of [articleTable] past its owner filter.
extension ArticleUnscoped
    on
        TableClient<
          Article,
          ArticleId,
          ArticleWhere,
          ArticleUpdate,
          ArticleDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Article, ArticleId, ArticleWhere, ArticleUpdate, ArticleDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [articleTable] to another owner.
extension ArticleTransfer
    on FilteredQuery<Article, ArticleWhere, ArticleUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The rows of [articleTable] that reference a row of [customerTable]
/// through `owner_id`, read with it by `include`.
extension ArticleOfCustomer on CustomerWhere {
  /// The rows of [articleTable] whose `owner_id` names this row.
  HasMany<CustomerWhere, Customer, Article, ArticleWhere, Article>
  get articles => HasMany.of(articleTable, 'owner_id', 'id', this);
}

/// The row of [customerTable] that a row of [articleTable] names in
/// `owner_id`, read with it by `include`.
extension ArticleOwnerIdRow on ArticleWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<ArticleWhere, Article, Customer, CustomerWhere, Customer>
  get owner => BelongsTo.of(customerTable, 'owner_id', 'id', this);
}

/// The identifier of a row of [Announcement].
extension type const AnnouncementId(String value) implements String {}

/// A row of `announcements`, declared by `announcements` in `lib/shop.dart`.
final class Announcement implements JsonModel {
  /// The row of the given columns.
  const Announcement({required this.id, required this.body});

  /// The row [json] holds, as Postgres writes it.
  factory Announcement.fromJson(Map<String, Object?> json) =>
      _$AnnouncementFromJson(json);

  /// The column `id` of `announcements`.
  final AnnouncementId id;

  /// The column `body` of `announcements`.
  final String body;

  @override
  Map<String, Object?> toJson() => _$AnnouncementToJson(this);
}

Announcement _$AnnouncementFromJson(Map<String, Object?> json) => Announcement(
  id: json['id']! as AnnouncementId,
  body: json['body']! as String,
);

Map<String, Object?> _$AnnouncementToJson(Announcement value) => {
  'id': value.id,
  'body': value.body,
};

/// The values an insert or an upsert of [Announcement] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class AnnouncementDraft {
  /// A row of [Announcement] to write.
  const AnnouncementDraft({required this.id, required this.body});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory AnnouncementDraft.of(Announcement row) =>
      AnnouncementDraft(id: row.id, body: row.body);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory AnnouncementDraft.sample({AnnouncementId? id, String? body}) =>
      AnnouncementDraft(
        id: id ?? AnnouncementId(Identifier.next()),
        body: body ?? 'sample',
      );

  /// The column `id`.
  final AnnouncementId id;

  /// The column `body`.
  final String body;
}

Map<String, Object?> _$AnnouncementDraftToRow(AnnouncementDraft value) => {
  'id': value.id,
  'body': value.body,
};

/// The typed columns of [Announcement], on which a `where` writes its conditions.
final class AnnouncementWhere extends Where<AnnouncementWhere> {
  @override
  AnnouncementWhere fresh() => AnnouncementWhere();

  /// The column `id`.
  Field<AnnouncementWhere, AnnouncementId> get id =>
      equality<AnnouncementId>('id', (json) => json! as AnnouncementId);

  /// The column `body`.
  TextField<AnnouncementWhere, String> get body =>
      text<String>('body', (json) => json! as String);
}

/// The values an update of [Announcement] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class AnnouncementUpdate extends Updates<AnnouncementUpdate> {
  /// Sets the column `body`.
  AnnouncementUpdate body(String value) => assign('body', value);
}

/// The table `announcements`, whose rows are [Announcement], keyed by [AnnouncementId]
/// and written from [AnnouncementDraft].
final announcementTable =
    TableClient<
      Announcement,
      AnnouncementId,
      AnnouncementWhere,
      AnnouncementUpdate,
      AnnouncementDraft
    >(
      const TableSchema(
        'announcements',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'body',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
        ],

        policies: [
          PolicySchema(write: false, grantee: PolicyGrantee.signedIn),
          PolicySchema(write: true, grantee: PolicyGrantee.role, role: 'admin'),
        ],
      ),
      read: _$AnnouncementFromJson,
      write: _$AnnouncementDraftToRow,
      columns: AnnouncementWhere.new,
      updates: AnnouncementUpdate.new,
    );

/// The queries of [announcementTable] past its owner filter.
extension AnnouncementUnscoped
    on
        TableClient<
          Announcement,
          AnnouncementId,
          AnnouncementWhere,
          AnnouncementUpdate,
          AnnouncementDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Announcement,
    AnnouncementId,
    AnnouncementWhere,
    AnnouncementUpdate,
    AnnouncementDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// A row of `favorites`, declared by `favorites` in `lib/shop.dart`.
final class Favorite implements JsonModel {
  /// The row of the given columns.
  const Favorite({
    required this.customerId,
    required this.articleId,
    required this.label,
    required this.version,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Favorite.fromJson(Map<String, Object?> json) =>
      _$FavoriteFromJson(json);

  /// The column `customer_id` of `favorites`.
  final CustomerId customerId;

  /// The column `article_id` of `favorites`.
  final ArticleId articleId;

  /// The column `label` of `favorites`.
  final String label;

  /// The column `version` of `favorites`.
  final int version;

  @override
  Map<String, Object?> toJson() => _$FavoriteToJson(this);
}

Favorite _$FavoriteFromJson(Map<String, Object?> json) => Favorite(
  customerId: json['customer_id']! as CustomerId,
  articleId: json['article_id']! as ArticleId,
  label: json['label']! as String,
  version: (json['version']! as num).toInt(),
);

Map<String, Object?> _$FavoriteToJson(Favorite value) => {
  'customer_id': value.customerId,
  'article_id': value.articleId,
  'label': value.label,
  'version': value.version,
};

/// The values an insert or an upsert of [Favorite] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class FavoriteDraft {
  /// A row of [Favorite] to write.
  const FavoriteDraft({
    required this.articleId,
    required this.label,
    this.customerId,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory FavoriteDraft.of(Favorite row) => FavoriteDraft(
    customerId: row.customerId,
    articleId: row.articleId,
    label: row.label,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory FavoriteDraft.sample({
    required ArticleId articleId,
    CustomerId? customerId,
    String? label,
  }) => FavoriteDraft(
    customerId: customerId,
    articleId: articleId,
    label: label ?? 'sample',
  );

  /// The column `customer_id`.
  final CustomerId? customerId;

  /// The column `article_id`.
  final ArticleId articleId;

  /// The column `label`.
  final String label;
}

Map<String, Object?> _$FavoriteDraftToRow(FavoriteDraft value) => {
  'customer_id': value.customerId,
  'article_id': value.articleId,
  'label': value.label,
};

/// The typed columns of [Favorite], on which a `where` writes its conditions.
final class FavoriteWhere extends Where<FavoriteWhere> {
  @override
  FavoriteWhere fresh() => FavoriteWhere();

  /// The column `customer_id`.
  Field<FavoriteWhere, CustomerId> get customerId =>
      equality<CustomerId>('customer_id', (json) => json! as CustomerId);

  /// The column `article_id`.
  Field<FavoriteWhere, ArticleId> get articleId =>
      equality<ArticleId>('article_id', (json) => json! as ArticleId);

  /// The column `label`.
  TextField<FavoriteWhere, String> get label =>
      text<String>('label', (json) => json! as String);

  /// The column `version`.
  OrderedField<FavoriteWhere, int> get version =>
      ordered<int>('version', (json) => (json! as num).toInt());
}

/// The values an update of [Favorite] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class FavoriteUpdate extends Updates<FavoriteUpdate> {
  /// Sets the column `label`.
  FavoriteUpdate label(String value) => assign('label', value);
}

/// The table `favorites`, whose rows are [Favorite], keyed by [CustomerId]
/// and written from [FavoriteDraft].
final favoriteTable =
    TableClient<
      Favorite,
      (CustomerId, ArticleId),
      FavoriteWhere,
      FavoriteUpdate,
      FavoriteDraft
    >(
      const TableSchema(
        'favorites',
        [
          ColumnSchema(
            name: 'customer_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
            references: ForeignKey(
              'customers',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'article_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
            references: ForeignKey(
              'articles',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'label',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'version',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
            defaultSql: '1',
          ),
        ],

        owner: 'customer_id',
        version: 'version',
      ),
      read: _$FavoriteFromJson,
      write: _$FavoriteDraftToRow,
      columns: FavoriteWhere.new,
      updates: FavoriteUpdate.new,
      keys: ['customer_id', 'article_id'],
      keyValues: (key) => [key.$1, key.$2],
      owner: 'customer_id',
    );

/// The queries of [favoriteTable] past its owner filter.
extension FavoriteUnscoped
    on
        TableClient<
          Favorite,
          (CustomerId, ArticleId),
          FavoriteWhere,
          FavoriteUpdate,
          FavoriteDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Favorite,
    (CustomerId, ArticleId),
    FavoriteWhere,
    FavoriteUpdate,
    FavoriteDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [favoriteTable] to another owner.
extension FavoriteTransfer
    on FilteredQuery<Favorite, FavoriteWhere, FavoriteUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The writes of [favoriteTable] refused when the row changed since it was read.
extension FavoriteVersions
    on
        TableClient<
          Favorite,
          (CustomerId, ArticleId),
          FavoriteWhere,
          FavoriteUpdate,
          FavoriteDraft
        > {
  /// Sets the values [values] writes on the row [row] was read from, and
  /// answers it as stored; a `conflict` failure when the row changed or was
  /// deleted since, so that a write never erases another it did not see.
  Future<WriteResult<Favorite>> updateIfUnchanged(
    Favorite row,
    FavoriteUpdate Function(FavoriteUpdate o) values,
  ) =>
      // ignore: invalid_use_of_internal_member
      session.updateIfUnchanged(
        (row.customerId, row.articleId),
        row.version,
        values,
      );

  /// Deletes the row [row] was read from; a `conflict` failure when it
  /// changed or was deleted since.
  Future<WriteResult<void>> deleteIfUnchanged(Favorite row) =>
      // ignore: invalid_use_of_internal_member
      session.deleteIfUnchanged((row.customerId, row.articleId), row.version);
}

/// The writes of a session of [favoriteTable] refused when the row changed since
/// it was read.
extension FavoriteSessionVersions
    on
        TableSession<
          Favorite,
          (CustomerId, ArticleId),
          FavoriteWhere,
          FavoriteUpdate,
          FavoriteDraft
        > {
  /// Sets the values [values] writes on the row [row] was read from, and
  /// answers it as stored; a `conflict` failure when the row changed or was
  /// deleted since, so that a write never erases another it did not see.
  Future<WriteResult<Favorite>> updateIfUnchanged(
    Favorite row,
    FavoriteUpdate Function(FavoriteUpdate o) values,
  ) =>
      // ignore: invalid_use_of_internal_member
      this.updateIfUnchanged(
        (row.customerId, row.articleId),
        row.version,
        values,
      );

  /// Deletes the row [row] was read from; a `conflict` failure when it
  /// changed or was deleted since.
  Future<WriteResult<void>> deleteIfUnchanged(Favorite row) =>
      // ignore: invalid_use_of_internal_member
      this.deleteIfUnchanged((row.customerId, row.articleId), row.version);
}

/// The rows of [favoriteTable] that reference a row of [customerTable]
/// through `customer_id`, read with it by `include`.
extension FavoriteOfCustomer on CustomerWhere {
  /// The rows of [favoriteTable] whose `customer_id` names this row.
  HasMany<CustomerWhere, Customer, Favorite, FavoriteWhere, Favorite>
  get favorites => HasMany.of(favoriteTable, 'customer_id', 'id', this);
}

/// The row of [customerTable] that a row of [favoriteTable] names in
/// `customer_id`, read with it by `include`.
extension FavoriteCustomerIdRow on FavoriteWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<FavoriteWhere, Favorite, Customer, CustomerWhere, Customer>
  get customer => BelongsTo.of(customerTable, 'customer_id', 'id', this);
}

/// The rows of [favoriteTable] that reference a row of [articleTable]
/// through `article_id`, read with it by `include`.
extension FavoriteOfArticle on ArticleWhere {
  /// The rows of [favoriteTable] whose `article_id` names this row.
  HasMany<ArticleWhere, Article, Favorite, FavoriteWhere, Favorite>
  get favorites => HasMany.of(favoriteTable, 'article_id', 'id', this);
}

/// The row of [articleTable] that a row of [favoriteTable] names in
/// `article_id`, read with it by `include`.
extension FavoriteArticleIdRow on FavoriteWhere {
  /// The row of [articleTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<FavoriteWhere, Favorite, Article, ArticleWhere, Article>
  get article => BelongsTo.of(articleTable, 'article_id', 'id', this);
}

/// The identifier of a row of [NoteTag].
extension type const NoteTagId(String value) implements String {}

/// A row of `note_tags`, declared by `noteTags` in `lib/shop.dart`.
final class NoteTag implements JsonModel {
  /// The row of the given columns.
  const NoteTag({required this.id, required this.noteBody, required this.tag});

  /// The row [json] holds, as Postgres writes it.
  factory NoteTag.fromJson(Map<String, Object?> json) =>
      _$NoteTagFromJson(json);

  /// The column `id` of `note_tags`.
  final NoteTagId id;

  /// The column `note_body` of `note_tags`.
  final String noteBody;

  /// The column `tag` of `note_tags`.
  final String tag;

  @override
  Map<String, Object?> toJson() => _$NoteTagToJson(this);
}

NoteTag _$NoteTagFromJson(Map<String, Object?> json) => NoteTag(
  id: json['id']! as NoteTagId,
  noteBody: json['note_body']! as String,
  tag: json['tag']! as String,
);

Map<String, Object?> _$NoteTagToJson(NoteTag value) => {
  'id': value.id,
  'note_body': value.noteBody,
  'tag': value.tag,
};

/// The values an insert or an upsert of [NoteTag] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class NoteTagDraft {
  /// A row of [NoteTag] to write.
  const NoteTagDraft({
    required this.id,
    required this.noteBody,
    required this.tag,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory NoteTagDraft.of(NoteTag row) =>
      NoteTagDraft(id: row.id, noteBody: row.noteBody, tag: row.tag);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory NoteTagDraft.sample({
    required String noteBody,
    NoteTagId? id,
    String? tag,
  }) => NoteTagDraft(
    id: id ?? NoteTagId(Identifier.next()),
    noteBody: noteBody,
    tag: tag ?? 'sample',
  );

  /// The column `id`.
  final NoteTagId id;

  /// The column `note_body`.
  final String noteBody;

  /// The column `tag`.
  final String tag;
}

Map<String, Object?> _$NoteTagDraftToRow(NoteTagDraft value) => {
  'id': value.id,
  'note_body': value.noteBody,
  'tag': value.tag,
};

/// The typed columns of [NoteTag], on which a `where` writes its conditions.
final class NoteTagWhere extends Where<NoteTagWhere> {
  @override
  NoteTagWhere fresh() => NoteTagWhere();

  /// The column `id`.
  Field<NoteTagWhere, NoteTagId> get id =>
      equality<NoteTagId>('id', (json) => json! as NoteTagId);

  /// The column `note_body`.
  TextField<NoteTagWhere, String> get noteBody =>
      text<String>('note_body', (json) => json! as String);

  /// The column `tag`.
  TextField<NoteTagWhere, String> get tag =>
      text<String>('tag', (json) => json! as String);
}

/// The values an update of [NoteTag] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class NoteTagUpdate extends Updates<NoteTagUpdate> {
  /// Sets the column `note_body`.
  NoteTagUpdate noteBody(String value) => assign('note_body', value);

  /// Sets the column `tag`.
  NoteTagUpdate tag(String value) => assign('tag', value);
}

/// The table `note_tags`, whose rows are [NoteTag], keyed by [NoteTagId]
/// and written from [NoteTagDraft].
final noteTagTable =
    TableClient<NoteTag, NoteTagId, NoteTagWhere, NoteTagUpdate, NoteTagDraft>(
      const TableSchema('note_tags', [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
        ColumnSchema(
          name: 'note_body',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
          references: ForeignKey('notes', 'body', onDelete: OnChange.cascade),
        ),
        ColumnSchema(
          name: 'tag',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
        ),
      ]),
      read: _$NoteTagFromJson,
      write: _$NoteTagDraftToRow,
      columns: NoteTagWhere.new,
      updates: NoteTagUpdate.new,
    );

/// The queries of [noteTagTable] past its owner filter.
extension NoteTagUnscoped
    on
        TableClient<
          NoteTag,
          NoteTagId,
          NoteTagWhere,
          NoteTagUpdate,
          NoteTagDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<NoteTag, NoteTagId, NoteTagWhere, NoteTagUpdate, NoteTagDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [noteTagTable] that reference a row of [noteTable]
/// through `note_body`, read with it by `include`.
extension NoteTagOfNote on NoteWhere {
  /// The rows of [noteTagTable] whose `note_body` names this row.
  HasMany<NoteWhere, Note, NoteTag, NoteTagWhere, NoteTag> get noteTags =>
      HasMany.of(noteTagTable, 'note_body', 'body', this);
}

/// The row of [noteTable] that a row of [noteTagTable] names in
/// `note_body`, read with it by `include`.
extension NoteTagNoteBodyRow on NoteTagWhere {
  /// The row of [noteTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<NoteTagWhere, NoteTag, Note, NoteWhere, Note> get noteBodyRow =>
      BelongsTo.of(noteTable, 'note_body', 'body', this);
}

/// The identifier of a row of [FavoriteNote].
extension type const FavoriteNoteId(String value) implements String {}

/// A row of `favorite_notes`, declared by `favoriteNotes` in `lib/shop.dart`.
final class FavoriteNote implements JsonModel {
  /// The row of the given columns.
  const FavoriteNote({
    required this.id,
    required this.customerId,
    required this.articleId,
    required this.body,
  });

  /// The row [json] holds, as Postgres writes it.
  factory FavoriteNote.fromJson(Map<String, Object?> json) =>
      _$FavoriteNoteFromJson(json);

  /// The column `id` of `favorite_notes`.
  final FavoriteNoteId id;

  /// The column `customer_id` of `favorite_notes`.
  final CustomerId customerId;

  /// The column `article_id` of `favorite_notes`.
  final ArticleId articleId;

  /// The column `body` of `favorite_notes`.
  final String body;

  @override
  Map<String, Object?> toJson() => _$FavoriteNoteToJson(this);
}

FavoriteNote _$FavoriteNoteFromJson(Map<String, Object?> json) => FavoriteNote(
  id: json['id']! as FavoriteNoteId,
  customerId: json['customer_id']! as CustomerId,
  articleId: json['article_id']! as ArticleId,
  body: json['body']! as String,
);

Map<String, Object?> _$FavoriteNoteToJson(FavoriteNote value) => {
  'id': value.id,
  'customer_id': value.customerId,
  'article_id': value.articleId,
  'body': value.body,
};

/// The values an insert or an upsert of [FavoriteNote] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class FavoriteNoteDraft {
  /// A row of [FavoriteNote] to write.
  const FavoriteNoteDraft({
    required this.id,
    required this.articleId,
    required this.body,
    this.customerId,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory FavoriteNoteDraft.of(FavoriteNote row) => FavoriteNoteDraft(
    id: row.id,
    customerId: row.customerId,
    articleId: row.articleId,
    body: row.body,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory FavoriteNoteDraft.sample({
    FavoriteNoteId? id,
    CustomerId? customerId,
    ArticleId? articleId,
    String? body,
  }) => FavoriteNoteDraft(
    id: id ?? FavoriteNoteId(Identifier.next()),
    customerId: customerId,
    articleId: articleId ?? ArticleId(Identifier.next()),
    body: body ?? 'sample',
  );

  /// The column `id`.
  final FavoriteNoteId id;

  /// The column `customer_id`.
  final CustomerId? customerId;

  /// The column `article_id`.
  final ArticleId articleId;

  /// The column `body`.
  final String body;
}

Map<String, Object?> _$FavoriteNoteDraftToRow(FavoriteNoteDraft value) => {
  'id': value.id,
  'customer_id': value.customerId,
  'article_id': value.articleId,
  'body': value.body,
};

/// The typed columns of [FavoriteNote], on which a `where` writes its conditions.
final class FavoriteNoteWhere extends Where<FavoriteNoteWhere> {
  @override
  FavoriteNoteWhere fresh() => FavoriteNoteWhere();

  /// The column `id`.
  Field<FavoriteNoteWhere, FavoriteNoteId> get id =>
      equality<FavoriteNoteId>('id', (json) => json! as FavoriteNoteId);

  /// The column `customer_id`.
  Field<FavoriteNoteWhere, CustomerId> get customerId =>
      equality<CustomerId>('customer_id', (json) => json! as CustomerId);

  /// The column `article_id`.
  Field<FavoriteNoteWhere, ArticleId> get articleId =>
      equality<ArticleId>('article_id', (json) => json! as ArticleId);

  /// The column `body`.
  TextField<FavoriteNoteWhere, String> get body =>
      text<String>('body', (json) => json! as String);
}

/// The values an update of [FavoriteNote] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class FavoriteNoteUpdate extends Updates<FavoriteNoteUpdate> {
  /// Sets the column `article_id`.
  FavoriteNoteUpdate articleId(ArticleId value) => assign('article_id', value);

  /// Sets the column `body`.
  FavoriteNoteUpdate body(String value) => assign('body', value);
}

/// The table `favorite_notes`, whose rows are [FavoriteNote], keyed by [FavoriteNoteId]
/// and written from [FavoriteNoteDraft].
final favoriteNoteTable =
    TableClient<
      FavoriteNote,
      FavoriteNoteId,
      FavoriteNoteWhere,
      FavoriteNoteUpdate,
      FavoriteNoteDraft
    >(
      const TableSchema(
        'favorite_notes',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'customer_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              'customers',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'article_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
          ),
          ColumnSchema(
            name: 'body',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
        ],

        owner: 'customer_id',
        indexes: [
          IndexSchema([('customer_id', false), ('article_id', false)]),
        ],
        foreignKeys: [
          CompositeForeignKey(
            columns: ['customer_id', 'article_id'],
            table: 'favorites',
            targets: ['customer_id', 'article_id'],
            onDelete: OnChange.cascade,
          ),
        ],
      ),
      read: _$FavoriteNoteFromJson,
      write: _$FavoriteNoteDraftToRow,
      columns: FavoriteNoteWhere.new,
      updates: FavoriteNoteUpdate.new,

      owner: 'customer_id',
    );

/// The queries of [favoriteNoteTable] past its owner filter.
extension FavoriteNoteUnscoped
    on
        TableClient<
          FavoriteNote,
          FavoriteNoteId,
          FavoriteNoteWhere,
          FavoriteNoteUpdate,
          FavoriteNoteDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    FavoriteNote,
    FavoriteNoteId,
    FavoriteNoteWhere,
    FavoriteNoteUpdate,
    FavoriteNoteDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The transfer of rows of [favoriteNoteTable] to another owner.
extension FavoriteNoteTransfer
    on FilteredQuery<FavoriteNote, FavoriteNoteWhere, FavoriteNoteUpdate> {
  /// Gives the rows of this query to [owner], and answers how many changed
  /// hands.
  ///
  /// The rows are the caller's own, or every row of an `unscoped` query;
  /// [system] proves the route decided the transfer, since the rows leave
  /// the reach of the caller.
  Future<WriteResult<int>> transferTo(CustomerId owner, System system) =>
      // ignore: invalid_use_of_internal_member
      transferOwner(system, owner);
}

/// The rows of [favoriteNoteTable] that reference a row of [customerTable]
/// through `customer_id`, read with it by `include`.
extension FavoriteNoteOfCustomer on CustomerWhere {
  /// The rows of [favoriteNoteTable] whose `customer_id` names this row.
  HasMany<
    CustomerWhere,
    Customer,
    FavoriteNote,
    FavoriteNoteWhere,
    FavoriteNote
  >
  get favoriteNotes => HasMany.of(favoriteNoteTable, 'customer_id', 'id', this);
}

/// The row of [customerTable] that a row of [favoriteNoteTable] names in
/// `customer_id`, read with it by `include`.
extension FavoriteNoteCustomerIdRow on FavoriteNoteWhere {
  /// The row of [customerTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<FavoriteNoteWhere, FavoriteNote, Customer, CustomerWhere, Customer>
  get customer => BelongsTo.of(customerTable, 'customer_id', 'id', this);
}

/// The identifier of a row of [Booking].
extension type const BookingId(String value) implements String {}

/// A row of `bookings`, declared by `bookings` in `lib/shop.dart`.
final class Booking implements JsonModel {
  /// The row of the given columns.
  const Booking({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    required this.code,
    required this.codeKey,
    this.cardId,
    this.transferId,
    this.roomId,
    this.slot,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Booking.fromJson(Map<String, Object?> json) =>
      _$BookingFromJson(json);

  /// The column `id` of `bookings`.
  final BookingId id;

  /// The column `starts_at` of `bookings`.
  final DateTime startsAt;

  /// The column `ends_at` of `bookings`.
  final DateTime endsAt;

  /// The column `code` of `bookings`.
  final String code;

  /// The column `code_key` of `bookings`.
  final String codeKey;

  /// The column `card_id` of `bookings`.
  final String? cardId;

  /// The column `transfer_id` of `bookings`.
  final String? transferId;

  /// The column `room_id` of `bookings`.
  final ArticleId? roomId;

  /// The column `slot` of `bookings`.
  final PgRange<DateTime>? slot;

  @override
  Map<String, Object?> toJson() => _$BookingToJson(this);
}

Booking _$BookingFromJson(Map<String, Object?> json) => Booking(
  id: json['id']! as BookingId,
  startsAt: pgDecodeTimestamptz(json['starts_at']),
  endsAt: pgDecodeTimestamptz(json['ends_at']),
  code: json['code']! as String,
  codeKey: json['code_key']! as String,
  cardId: json['card_id'] as String?,
  transferId: json['transfer_id'] as String?,
  roomId: json['room_id'] as ArticleId?,
  slot: json['slot'] == null ? null : pgDecodeTimestamptzRange(json['slot']),
);

Map<String, Object?> _$BookingToJson(Booking value) => {
  'id': value.id,
  'starts_at': pgEncodeTimestamptz(value.startsAt),
  'ends_at': pgEncodeTimestamptz(value.endsAt),
  'code': value.code,
  'code_key': value.codeKey,
  'card_id': value.cardId,
  'transfer_id': value.transferId,
  'room_id': value.roomId,
  'slot': value.slot == null ? null : pgEncodeTimestamptzRange(value.slot!),
};

/// The values an insert or an upsert of [Booking] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class BookingDraft {
  /// A row of [Booking] to write.
  const BookingDraft({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    required this.code,
    this.cardId,
    this.transferId,
    this.roomId,
    this.slot,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory BookingDraft.of(Booking row) => BookingDraft(
    id: row.id,
    startsAt: row.startsAt,
    endsAt: row.endsAt,
    code: row.code,
    cardId: row.cardId,
    transferId: row.transferId,
    roomId: row.roomId,
    slot: row.slot,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory BookingDraft.sample({
    BookingId? id,
    DateTime? startsAt,
    DateTime? endsAt,
    String? code,
    String? cardId,
    String? transferId,
    ArticleId? roomId,
    PgRange<DateTime>? slot,
  }) => BookingDraft(
    id: id ?? BookingId(Identifier.next()),
    startsAt: startsAt ?? DateTime.utc(2026),
    endsAt: endsAt ?? DateTime.utc(2026),
    code: code ?? 'sample',
    cardId: cardId,
    transferId: transferId,
    roomId: roomId,
    slot: slot,
  );

  /// The column `id`.
  final BookingId id;

  /// The column `starts_at`.
  final DateTime startsAt;

  /// The column `ends_at`.
  final DateTime endsAt;

  /// The column `code`.
  final String code;

  /// The column `card_id`.
  final String? cardId;

  /// The column `transfer_id`.
  final String? transferId;

  /// The column `room_id`.
  final ArticleId? roomId;

  /// The column `slot`.
  final PgRange<DateTime>? slot;
}

Map<String, Object?> _$BookingDraftToRow(BookingDraft value) => {
  'id': value.id,
  'starts_at': pgEncodeTimestamptz(value.startsAt),
  'ends_at': pgEncodeTimestamptz(value.endsAt),
  'code': pgCheckLength(value.code, 2, 8, 'code'),
  'card_id': value.cardId == null
      ? null
      : pgCheckMatches(value.cardId!, r'^card_[a-z0-9]+$', 'cardId'),
  'transfer_id': value.transferId,
  'room_id': value.roomId,
  'slot': value.slot == null ? null : pgEncodeTimestamptzRange(value.slot!),
};

/// The typed columns of [Booking], on which a `where` writes its conditions.
final class BookingWhere extends Where<BookingWhere> {
  @override
  BookingWhere fresh() => BookingWhere();

  /// The column `id`.
  Field<BookingWhere, BookingId> get id =>
      equality<BookingId>('id', (json) => json! as BookingId);

  /// The column `starts_at`.
  OrderedField<BookingWhere, DateTime> get startsAt =>
      ordered<DateTime>('starts_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `ends_at`.
  OrderedField<BookingWhere, DateTime> get endsAt =>
      ordered<DateTime>('ends_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `code`.
  TextField<BookingWhere, String> get code =>
      text<String>('code', (json) => json! as String);

  /// The column `code_key`.
  TextField<BookingWhere, String> get codeKey =>
      text<String>('code_key', (json) => json! as String);

  /// The column `card_id`.
  NullableTextField<BookingWhere, String> get cardId =>
      nullableText<String>('card_id', (json) => json as String?);

  /// The column `transfer_id`.
  NullableTextField<BookingWhere, String> get transferId =>
      nullableText<String>('transfer_id', (json) => json as String?);

  /// The column `room_id`.
  NullableField<BookingWhere, ArticleId> get roomId =>
      nullableEquality<ArticleId>('room_id', (json) => json as ArticleId?);

  /// The column `slot`.
  NullableField<BookingWhere, PgRange<DateTime>> get slot =>
      nullableEquality<PgRange<DateTime>>(
        'slot',
        (json) => json == null ? null : pgDecodeTimestamptzRange(json),
        pgEncodeTimestamptzRange,
      );
}

/// The values an update of [Booking] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class BookingUpdate extends Updates<BookingUpdate> {
  /// Sets the column `starts_at`.
  BookingUpdate startsAt(DateTime value) =>
      assign('starts_at', pgEncodeTimestamptz(value));

  /// Sets the column `ends_at`.
  BookingUpdate endsAt(DateTime value) =>
      assign('ends_at', pgEncodeTimestamptz(value));

  /// Sets the column `code`.
  BookingUpdate code(String value) =>
      assign('code', pgCheckLength(value, 2, 8, 'code'));

  /// Sets the column `card_id`.
  BookingUpdate cardId(String? value) => assign(
    'card_id',
    value == null ? null : pgCheckMatches(value, r'^card_[a-z0-9]+$', 'cardId'),
  );

  /// Sets the column `transfer_id`.
  BookingUpdate transferId(String? value) => assign('transfer_id', value);

  /// Sets the column `room_id`.
  BookingUpdate roomId(ArticleId? value) => assign('room_id', value);

  /// Sets the column `slot`.
  BookingUpdate slot(PgRange<DateTime>? value) =>
      assign('slot', value == null ? null : pgEncodeTimestamptzRange(value));
}

/// The table `bookings`, whose rows are [Booking], keyed by [BookingId]
/// and written from [BookingDraft].
final bookingTable =
    TableClient<Booking, BookingId, BookingWhere, BookingUpdate, BookingDraft>(
      const TableSchema(
        'bookings',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'starts_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'ends_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'code',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            check: 'char_length(code) BETWEEN 2 AND 8',
          ),
          ColumnSchema(
            name: 'code_key',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            generated: Generated('lower(code)'),
          ),
          ColumnSchema(
            name: 'card_id',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            check: r"card_id ~ '^card_[a-z0-9]+$'",
          ),
          ColumnSchema(
            name: 'transfer_id',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'room_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: false,
          ),
          ColumnSchema(
            name: 'slot',
            sqlType: 'tstzrange',
            catalogType: 'tstzrange',
            notNull: false,
          ),
        ],

        indexes: [
          IndexSchema([('code', false), ('starts_at', false)], unique: true),
        ],

        checks: [
          'starts_at < ends_at',
          'num_nonnulls(card_id, transfer_id) = 1',
        ],
        exclusions: [
          (['room_id'], 'slot'),
        ],
      ),
      read: _$BookingFromJson,
      write: _$BookingDraftToRow,
      columns: BookingWhere.new,
      updates: BookingUpdate.new,
    );

/// The queries of [bookingTable] past its owner filter.
extension BookingUnscoped
    on
        TableClient<
          Booking,
          BookingId,
          BookingWhere,
          BookingUpdate,
          BookingDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Booking, BookingId, BookingWhere, BookingUpdate, BookingDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// A row of the view `order_totals`, declared by `orderTotals` in `lib/shop.dart`.
final class OrderTotal implements JsonModel {
  /// The row of the given columns.
  const OrderTotal({required this.ownerId, required this.orders});

  /// The row [json] holds, as Postgres writes it.
  factory OrderTotal.fromJson(Map<String, Object?> json) =>
      _$OrderTotalFromJson(json);

  /// The column `owner_id` of `order_totals`.
  final CustomerId ownerId;

  /// The column `orders` of `order_totals`.
  final int orders;

  @override
  Map<String, Object?> toJson() => _$OrderTotalToJson(this);
}

OrderTotal _$OrderTotalFromJson(Map<String, Object?> json) => OrderTotal(
  ownerId: json['owner_id']! as CustomerId,
  orders: (json['orders']! as num).toInt(),
);

Map<String, Object?> _$OrderTotalToJson(OrderTotal value) => {
  'owner_id': value.ownerId,
  'orders': value.orders,
};

/// The typed columns of [OrderTotal], on which a `where` writes its conditions.
final class OrderTotalWhere extends Where<OrderTotalWhere> {
  @override
  OrderTotalWhere fresh() => OrderTotalWhere();

  /// The column `owner_id`.
  Field<OrderTotalWhere, CustomerId> get ownerId =>
      equality<CustomerId>('owner_id', (json) => json! as CustomerId);

  /// The column `orders`.
  OrderedField<OrderTotalWhere, int> get orders =>
      ordered<int>('orders', (json) => (json! as num).toInt());
}

/// The updates of [OrderTotal], a view, which has no setter: a view takes no
/// write.
final class OrderTotalUpdate extends Updates<OrderTotalUpdate> {}

/// The view `order_totals`, whose rows are [OrderTotal], read and never
/// written.
final orderTotalTable =
    TableClient<
      OrderTotal,
      CustomerId,
      OrderTotalWhere,
      OrderTotalUpdate,
      Never
    >(
      const TableSchema(
        'order_totals',
        [
          ColumnSchema(
            name: 'owner_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'orders',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
          ),
        ],
        view: ViewSchema(
          'SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id',
        ),
      ),
      read: _$OrderTotalFromJson,
      write: (_) => const {},
      columns: OrderTotalWhere.new,
      updates: OrderTotalUpdate.new,
      key: 'owner_id',
    );

/// The queries of [orderTotalTable] past its owner filter.
extension OrderTotalUnscoped
    on
        TableClient<
          OrderTotal,
          CustomerId,
          OrderTotalWhere,
          OrderTotalUpdate,
          Never
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<OrderTotal, CustomerId, OrderTotalWhere, OrderTotalUpdate, Never>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// A row of the materialized view `order_counts`, declared by `orderCounts` in `lib/shop.dart`.
final class OrderCount implements JsonModel {
  /// The row of the given columns.
  const OrderCount({required this.ownerId, required this.orders});

  /// The row [json] holds, as Postgres writes it.
  factory OrderCount.fromJson(Map<String, Object?> json) =>
      _$OrderCountFromJson(json);

  /// The column `owner_id` of `order_counts`.
  final CustomerId ownerId;

  /// The column `orders` of `order_counts`.
  final int orders;

  @override
  Map<String, Object?> toJson() => _$OrderCountToJson(this);
}

OrderCount _$OrderCountFromJson(Map<String, Object?> json) => OrderCount(
  ownerId: json['owner_id']! as CustomerId,
  orders: (json['orders']! as num).toInt(),
);

Map<String, Object?> _$OrderCountToJson(OrderCount value) => {
  'owner_id': value.ownerId,
  'orders': value.orders,
};

/// The typed columns of [OrderCount], on which a `where` writes its conditions.
final class OrderCountWhere extends Where<OrderCountWhere> {
  @override
  OrderCountWhere fresh() => OrderCountWhere();

  /// The column `owner_id`.
  Field<OrderCountWhere, CustomerId> get ownerId =>
      equality<CustomerId>('owner_id', (json) => json! as CustomerId);

  /// The column `orders`.
  OrderedField<OrderCountWhere, int> get orders =>
      ordered<int>('orders', (json) => (json! as num).toInt());
}

/// The updates of [OrderCount], a view, which has no setter: a view takes no
/// write.
final class OrderCountUpdate extends Updates<OrderCountUpdate> {}

/// The materialized view `order_counts`, whose rows are [OrderCount], read and never
/// written.
final orderCountTable =
    TableClient<
      OrderCount,
      CustomerId,
      OrderCountWhere,
      OrderCountUpdate,
      Never
    >(
      const TableSchema(
        'order_counts',
        [
          ColumnSchema(
            name: 'owner_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'orders',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
          ),
        ],
        view: ViewSchema(
          'SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id',
          materialized: true,
        ),
      ),
      read: _$OrderCountFromJson,
      write: (_) => const {},
      columns: OrderCountWhere.new,
      updates: OrderCountUpdate.new,
      key: 'owner_id',
    );

/// The queries of [orderCountTable] past its owner filter.
extension OrderCountUnscoped
    on
        TableClient<
          OrderCount,
          CustomerId,
          OrderCountWhere,
          OrderCountUpdate,
          Never
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<OrderCount, CustomerId, OrderCountWhere, OrderCountUpdate, Never>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The refresh of [orderCountTable], a materialized view.
extension OrderCountRefresh
    on
        TableClient<
          OrderCount,
          CustomerId,
          OrderCountWhere,
          OrderCountUpdate,
          Never
        > {
  /// Computes the rows of this view again from its query, past the owner
  /// filter, proved by [system].
  Future<void> refresh(System system) =>
      DatabaseCapability.refresh(system, schema);
}

/// The tables of this project, one static member per table or view it declares,
/// and the members of `DatabaseCapability` the code of the project calls while
/// it serves. `scribe generate` writes this file from the declarations; it is
/// never edited by hand.
abstract final class Database {
  /// The table `everything`, declared by `everything` in `lib/everything.dart`.
  static final everything = everythingTable;

  /// The table `parcels`, declared by `parcels` in `lib/reactions.dart`.
  static final parcels = parcelTable;

  /// The table `items`, declared by `items` in `lib/reactions.dart`.
  static final items = itemTable;

  /// The table `nowhere`, declared by `ghosts` in `lib/reactions.dart`.
  static final ghosts = ghostTable;

  /// The table `__vault__`, declared by `vaults` in `lib/reactions.dart`.
  static final vaults = vaultTable;

  /// The table `a_table_whose_name_is_too_long_for_a_trigger_function`,
  /// declared by `longs` in `lib/reactions.dart`.
  static final longs = longTable;

  /// The table `customers`, declared by `customers` in `lib/shop.dart`.
  static final customers = customerTable;

  /// The table `orders`, declared by `orders` in `lib/shop.dart`.
  static final orders = orderTable;

  /// The table `notes`, declared by `notes` in `lib/shop.dart`.
  static final notes = noteTable;

  /// The table `order_lines`, declared by `orderLines` in `lib/shop.dart`.
  static final orderLines = orderLineTable;

  /// The table `teams`, declared by `teams` in `lib/shop.dart`.
  static final teams = teamTable;

  /// The table `team_members`, declared by `teamMembers` in `lib/shop.dart`.
  static final teamMembers = teamMemberTable;

  /// The table `documents`, declared by `documents` in `lib/shop.dart`.
  static final documents = documentTable;

  /// The table `articles`, declared by `articles` in `lib/shop.dart`.
  static final articles = articleTable;

  /// The table `announcements`, declared by `announcements` in `lib/shop.dart`.
  static final announcements = announcementTable;

  /// The table `favorites`, declared by `favorites` in `lib/shop.dart`.
  static final favorites = favoriteTable;

  /// The table `note_tags`, declared by `noteTags` in `lib/shop.dart`.
  static final noteTags = noteTagTable;

  /// The table `favorite_notes`, declared by `favoriteNotes` in
  /// `lib/shop.dart`.
  static final favoriteNotes = favoriteNoteTable;

  /// The table `bookings`, declared by `bookings` in `lib/shop.dart`.
  static final bookings = bookingTable;

  /// The view `order_totals`, declared by `orderTotals` in `lib/shop.dart`.
  static final orderTotals = orderTotalTable;

  /// The view `order_counts`, declared by `orderCounts` in `lib/shop.dart`.
  static final orderCounts = orderCountTable;

  /// Runs [body] in a transaction, committed when it completes and rolled back
  /// when it throws; see `DatabaseCapability.transaction`.
  static Future<T> transaction<T>(Future<T> Function() body) =>
      DatabaseCapability.transaction(body);

  /// Runs [body] in a `SERIALIZABLE` transaction, run again on a conflict; see
  /// `DatabaseCapability.serializable`.
  static Future<T> serializable<T>(Future<T> Function() body) =>
      DatabaseCapability.serializable(body);

  /// Whether the current zone runs inside a transaction.
  static bool get inTransaction => DatabaseCapability.inTransaction;

  /// Runs [sql] with [parameters] past the owner filter that [system] proves;
  /// see `DatabaseCapability.unscopedSql`.
  static Future<List<Row>> unscopedSql(
    System system,
    String sql, [
    List<Object?> parameters = const [],
  ]) => DatabaseCapability.unscopedSql(system, sql, parameters);

  /// The last [limit] changes of the row [key] of the audited [table]; see
  /// `DatabaseCapability.history`.
  static Future<List<AuditEntry>> history(
    System system,
    String table,
    Object key, {
    int limit = 1000,
  }) => DatabaseCapability.history(system, table, key, limit: limit);

  /// Removes the rows past their lifetime, and answers how many of each table;
  /// see `DatabaseCapability.purgeExpired`.
  static Future<Map<String, int>> purgeExpired(
    System system, {
    int batchSize = 1000,
  }) => DatabaseCapability.purgeExpired(system, batchSize: batchSize);

  /// The number of rows of the table of [schema] as Postgres last counted them;
  /// see `DatabaseCapability.estimatedRows`.
  static Future<int> estimatedRows(System system, TableSchema schema) =>
      DatabaseCapability.estimatedRows(system, schema);

  /// Refreshes the materialized [view]; see `DatabaseCapability.refresh`.
  static Future<void> refresh(System system, TableSchema view) =>
      DatabaseCapability.refresh(system, view);

  /// How many changes of the tables wait for their reactions; see
  /// `DatabaseCapability.changeBacklog`.
  static Future<ChangeBacklog> changeBacklog() =>
      DatabaseCapability.changeBacklog();

  /// Gives every failed change its attempts again, and answers how many; see
  /// `DatabaseCapability.retryFailedChanges`.
  static Future<int> retryFailedChanges(System system) =>
      DatabaseCapability.retryFailedChanges(system);

  /// Every row the account [ownerId] owns, table by table; see
  /// `DatabaseCapability.exportOwner`.
  static Stream<(String, Map<String, Object?>)> exportOwner(
    System system,
    String ownerId,
  ) => DatabaseCapability.exportOwner(system, ownerId);
}
