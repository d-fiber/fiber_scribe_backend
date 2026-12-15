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
import 'package:fiber_scribe_backend/src/server/server_migrations.dart';
import 'package:test/test.dart';

void main() {
  tearDown(Migrations.reset);

  test('registers every owner a server opens in the order they run', () {
    const ServerMigrations(
      mail: true,
      bucket: true,
      auth: true,
      app: _registerApp,
      queue: true,
      cron: true,
    ).register();

    expect(Migrations.own, ['mail', 'storage', 'auth', 'queue', 'cron']);
    expect(Migrations.registered.keys, ['app']);
  });

  test('registers only the owners a server opens', () {
    const ServerMigrations(auth: true, cron: true).register();

    expect(Migrations.own, ['auth', 'cron']);
    expect(Migrations.registered, isEmpty);
  });

  test('keeps the place of an owner a capability registered as it opened', () {
    AuthCapability.registerTables();
    SmtpCapability.registerTables();

    const ServerMigrations(mail: true, auth: true, queue: true).register();

    expect(Migrations.own, ['auth', 'mail', 'queue']);
  });

  test('registers the nine tables of auth once, without a migration', () {
    AuthCapability.registerTables();
    AuthCapability.registerTables();

    expect(Migrations.own, ['auth']);
    expect(Migrations.registered, isEmpty);
    expect(Migrations.tables.map((table) => table.name), [
      '__accounts__',
      '__credentials__',
      '__account_bans__',
      '__account_devices__',
      '__sessions__',
      '__pending_tokens__',
      '__account_totp__',
      '__recovery_codes__',
      '__passkeys__',
    ]);
  });
}

void _registerApp() => Migrations.register('app', const []);
