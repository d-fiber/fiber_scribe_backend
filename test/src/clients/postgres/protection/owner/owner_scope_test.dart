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
import 'package:fiber_scribe_backend/src/clients/postgres/protection/owner/owner_scope.dart';
import 'package:fiber_scribe_backend/src/clients/postgres/table/condition/condition.dart';
import 'package:test/test.dart';

OwnerScope _resolve(
  Caller? caller, {
  String? owner = 'owner_id',
  bool unscoped = false,
}) {
  OwnerScope resolve() => OwnerScope.resolve(
    table: 'orders',
    ownerColumn: owner,
    unscoped: unscoped,
  );
  if (caller == null) return resolve();
  final scope = RequestScope(requestId: 'req-12345678')..identify(caller);
  return RequestScope.run(scope, resolve);
}

void main() {
  group('OwnerScope', () {
    test('reaches every row of a table without owner', () {
      expect(_resolve(null, owner: null), isA<Unrestricted>());
    });

    test('limits an authenticated caller to its own rows', () {
      final scope = _resolve(const AuthenticatedCaller(id: 'a1', role: 'user'));
      expect(scope, isA<OwnedBy>().having((s) => s.ownerId, 'ownerId', 'a1'));
    });

    test('gives any other caller no row', () {
      for (final caller in [Caller.anonymous, Caller.service, Caller.webhook]) {
        expect(_resolve(caller), isA<OwnedByNobody>(), reason: '$caller');
      }
    });

    test('refuses an owned table outside a request unless unscoped', () {
      expect(() => _resolve(null), throwsA(isA<UnscopedAccessError>()));
      expect(_resolve(null, unscoped: true), isA<Unrestricted>());
    });

    test('fills the owner of a row and refuses the row of another', () {
      const scope = OwnedBy('owner_id', 'a1');
      expect(scope.claim({'id': 'o1'}, granted: false), {
        'id': 'o1',
        'owner_id': 'a1',
      });
      expect(scope.claim({'owner_id': 'a1'}, granted: false), {
        'owner_id': 'a1',
      });
      expect(scope.claim({'owner_id': 'b2'}, granted: false), isNull);
      expect(
        scope.claim({'owner_id': 'b2'}, granted: true),
        {'owner_id': 'b2'},
        reason: 'a policy that grants writes lets the row through',
      );
    });

    test('writes a row only when a policy grants one to a non-owner', () {
      const nobody = OwnedByNobody('owner_id');
      expect(nobody.claim({'id': 'o1'}, granted: false), isNull);
      expect(nobody.claim({'id': 'o1'}, granted: true), {'id': 'o1'});
      expect(
        const Unrestricted().claim({'id': 'o1'}, granted: false),
        {'id': 'o1'},
      );
    });

    test('reaches its own rows by a condition, every row by none', () {
      expect(const Unrestricted().reachesEveryRow, isTrue);
      expect(const Unrestricted().ownedRows(write: false), isNull);
      expect(
        const OwnedBy('owner_id', 'a1').ownedRows(write: true),
        isA<OwnedRows>().having((c) => c.ownerId, 'ownerId', 'a1'),
      );
      expect(const OwnedByNobody(null).ownedRows(write: false), isNull);
      expect(const OwnedByNobody(null).reachesEveryRow, isFalse);
    });
  });
}
