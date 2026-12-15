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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

void main() {
  test(
    'reads a network with its prefix, and writes it back as Postgres does',
    () {
      final network = PgCidr.parse('10.20.0.0/16');
      expect((network.address.address, network.prefix), ('10.20.0.0', 16));
      expect(network.toString(), '10.20.0.0/16');
      expect(PgCidr.parse('2001:db8::/32').prefix, 32);
      expect(
        PgCidr.parse('10.0.0.1').prefix,
        32,
        reason: 'a host is its own network',
      );
    },
  );

  test('refuses a network that is not one', () {
    expect(() => PgCidr.parse('10.0.0/8'), throwsFormatException);
    expect(() => PgCidr.parse('10.0.0.0/x'), throwsFormatException);
    expect(() => PgCidr.parse('10.0.0.0/33'), throwsArgumentError);
  });

  test(
    'writes a network card address as Postgres does, and refuses others',
    () {
      expect(MacAddress.parse('08-00-2B-01-02-03'), '08:00:2b:01:02:03');
      expect(MacAddress.parse('08002b0102030405'), '08:00:2b:01:02:03:04:05');
      expect(() => MacAddress.parse('08:00:2b'), throwsFormatException);
      expect(
        () => MacAddress.parse('zz:00:2b:01:02:03'),
        throwsFormatException,
      );
    },
  );

  test('reads an inet without a mask, and refuses one with', () {
    expect(pgDecodeInet('192.168.0.1').address, '192.168.0.1');
    expect(() => pgDecodeInet('192.168.0.1/24'), throwsFormatException);
  });
}
