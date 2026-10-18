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

import 'dart:io';

import 'package:meta/meta.dart';

/// A network of a `cidr` column: an address and the count of its leading
/// bits that name the network.
///
/// [InternetAddress] holds an address without its mask, and a text
/// `10.20.0.0/16` would be parsed again at every use, so the generated code
/// of a `@Cidr` column reads and writes this type.
///
/// A network holds an IPv4 or IPv6 address and a prefix of 0 to 32 or 0 to
/// 128 bits, and compares by value.
///
/// It is parsed from the text Postgres writes:
///
/// ```dart
/// final office = PgCidr.parse('10.20.0.0/16');
/// office.address; // InternetAddress('10.20.0.0')
/// office.prefix;  // 16
/// ```
///
/// Postgres refuses a network whose address has bits set past [prefix],
/// `10.20.0.1/16`, with the error `22P02`, which the write throws rather
/// than answer as a refusal.
@immutable
final class PgCidr {
  /// The network of [address] whose first [prefix] bits name it.
  ///
  /// Throws an [ArgumentError] for a prefix past the bits of the address,
  /// 32 for IPv4 and 128 for IPv6.
  PgCidr(this.address, this.prefix) {
    final bits = address.type == InternetAddressType.IPv4 ? 32 : 128;
    if (prefix < 0 || prefix > bits) {
      throw ArgumentError.value(prefix, 'prefix', 'must be 0 to $bits');
    }
  }

  /// The network written as `10.20.0.0/16`.
  ///
  /// Throws a [FormatException] for a text that is not an address and a
  /// prefix.
  factory PgCidr.parse(String text) {
    final slash = text.indexOf('/');
    final address = InternetAddress.tryParse(
      slash < 0 ? text : text.substring(0, slash),
    );
    if (address == null) throw FormatException('Not a network', text);
    final bits = address.type == InternetAddressType.IPv4 ? 32 : 128;
    final prefix = slash < 0 ? bits : int.tryParse(text.substring(slash + 1));
    if (prefix == null) throw FormatException('Not a prefix', text);
    return PgCidr(address, prefix);
  }

  /// The first address of the network.
  final InternetAddress address;

  /// How many leading bits of [address] name the network.
  final int prefix;

  @override
  bool operator ==(Object other) =>
      other is PgCidr &&
      other.prefix == prefix &&
      other.address.address == address.address;

  @override
  int get hashCode => Object.hash(address.address, prefix);

  /// The network as Postgres writes it, `10.20.0.0/16`.
  @override
  String toString() => '${address.address}/$prefix';
}

/// The address of a network card, of a `macaddr` or `macaddr8` column, in
/// lowercase hexadecimal separated by colons, as Postgres writes it.
///
/// The same card is written `08-00-2B-01-02-03`, `08002b010203` or
/// `08:00:2b:01:02:03` depending on the system that reports it. Kept in the
/// one form Postgres answers, two equal addresses compare equal in Dart as
/// they do in the database.
///
/// The address is a [String] of six or eight bytes, which a function that
/// takes a text accepts as it is. It is built only by [MacAddress.parse] or
/// read from a column, and parsing brings any spelling to that one form:
///
/// ```dart
/// MacAddress.parse('08-00-2B-01-02-03'); // 08:00:2b:01:02:03
/// ```
extension type const MacAddress._(String value) implements String {
  /// The address in [text], six or eight bytes in hexadecimal separated by
  /// colons, dashes or nothing.
  ///
  /// Throws a [FormatException] for any other text.
  factory MacAddress.parse(String text) {
    final digits = text.replaceAll(RegExp('[:-]'), '').toLowerCase();
    if (!RegExp(r'^([0-9a-f]{12}|[0-9a-f]{16})$').hasMatch(digits)) {
      throw FormatException('Not a network card address', text);
    }
    final bytes = [
      for (var i = 0; i < digits.length; i += 2) digits.substring(i, i + 2),
    ];
    return MacAddress._(bytes.join(':'));
  }
}

/// The address of an `inet` value, written without a mask.
///
/// Throws a [FormatException] for a value that carries a network mask,
/// which a `cidr` column holds instead.
InternetAddress pgDecodeInet(Object? value) {
  final text = value! as String;
  return InternetAddress.tryParse(text) ??
      (throw FormatException('An inet with a mask; use a cidr column', text));
}

/// [value] as an `inet` value.
String pgEncodeInet(InternetAddress value) => value.address;

/// The network of a `cidr` value.
PgCidr pgDecodeCidr(Object? value) => PgCidr.parse(value! as String);

/// [value] as a `cidr` value.
String pgEncodeCidr(PgCidr value) => value.toString();

/// The address of a `macaddr` or `macaddr8` value, as Postgres writes it.
MacAddress pgDecodeMacaddr(Object? value) => MacAddress._(value! as String);
