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

/// An amount of data, stored as a whole number of bytes.
///
/// A limit is always written with a unit, `Size.megabytes(5)`, never as a bare
/// number whose unit the reader has to guess. Units are binary: a kilobyte is
/// 1024 bytes.
@immutable
final class Size implements Comparable<Size> {
  /// A size of [bytes] bytes, which must not be negative.
  ///
  /// A negative constant does not compile. A size built at run time is
  /// checked by [check] where it is read, such as a route's body limit when
  /// the server compiles its routes, since the assertions of a constructor
  /// are off in a production build.
  const Size.bytes(this.bytes) : assert(bytes >= 0, 'A size is not negative');

  /// A size of [kilobytes] times 1024 bytes.
  const Size.kilobytes(int kilobytes) : this.bytes(kilobytes * 1024);

  /// A size of [megabytes] times 1024 kilobytes.
  const Size.megabytes(int megabytes) : this.bytes(megabytes * 1024 * 1024);

  /// A size of [gigabytes] times 1024 megabytes.
  const Size.gigabytes(int gigabytes)
    : this.bytes(gigabytes * 1024 * 1024 * 1024);

  /// The number of bytes this size stands for.
  final int bytes;

  /// Throws an [ArgumentError] when this size is negative.
  ///
  /// A constant size never fails it; a size built at run time in a
  /// production build, where the assertions of the constructor are off, or
  /// one whose unit overflowed, can.
  ///
  /// ```dart
  /// Size.bytes(-1).check(); // throws
  /// ```
  @internal
  void check() {
    if (bytes < 0) {
      throw ArgumentError.value(bytes, 'bytes', 'is negative');
    }
  }

  /// Whether this size is larger than [other].
  bool operator >(Size other) => bytes > other.bytes;

  /// Whether this size is smaller than [other].
  bool operator <(Size other) => bytes < other.bytes;

  /// Whether this size is at least [other].
  bool operator >=(Size other) => bytes >= other.bytes;

  /// Whether this size is at most [other].
  bool operator <=(Size other) => bytes <= other.bytes;

  @override
  int compareTo(Size other) => bytes.compareTo(other.bytes);

  @override
  bool operator ==(Object other) => other is Size && other.bytes == bytes;

  @override
  int get hashCode => bytes.hashCode;

  /// This size in the largest unit that keeps it a whole number.
  ///
  /// ```dart
  /// Size.megabytes(5).toString() == '5 MB'
  /// Size.bytes(1500).toString() == '1500 B'
  /// ```
  @override
  String toString() {
    const units = ['GB', 'MB', 'KB'];
    for (final (index, unit) in units.indexed) {
      final factor = 1 << (10 * (units.length - index));
      if (bytes != 0 && bytes % factor == 0) return '${bytes ~/ factor} $unit';
    }
    return '$bytes B';
  }
}
