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

/// The declarations of the tables of `auth`, from which the generator
/// of `scribe_cli` writes `gen/database.dart` beside them.
///
/// scribe cannot run `scribe_cli`, which depends on it, so the generated file
/// is committed, and the test `model_golden_test.dart` of `scribe_cli`
/// generates it again from these declarations and compares the two, byte
/// for byte. A change here is followed by that test, which names the file
/// to copy back, and by a migration of `auth_migrations.dart`, which
/// creates what these declarations describe.
///
/// Every table hangs on `__accounts__` with `ON DELETE CASCADE`, so
/// deleting an account removes its credentials, devices, sessions, bans and
/// pending tokens. None has an owner: they are read by `auth` alone, for
/// whichever account a flow serves, never by a route of the project.
library;

import 'package:scribe/src/capabilities/capability.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/capabilities/storage/database/database_client.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/check.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/default.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/reference.dart';
import 'package:scribe/src/clients/postgres/schema/on_change.dart';

/// The table `__accounts__`, one row per account whatever its role.
///
/// The email is trimmed and in lower case, compared byte by byte, and
/// unique among the accounts of one role that have one; an account opened
/// through a provider that gave no email has none. The phone, in the form
/// E.164, follows the same rule. Two roles keep their own accounts, so one
/// person may hold an account in each, and a sign-up in one role never
/// learns that another role holds the address.
///
/// `package:scribe/accounts.dart` exports this function so that a table of
/// the project points at an account: the generator of `scribe_cli` reads this
/// declaration for the key, `AccountId`, and the table `__accounts__`,
/// and generates nothing of it in the project. A table whose rows belong
/// to an account owns them through that reference, and loses them with
/// the account.
///
/// ```dart
/// import 'package:scribe/accounts.dart';
///
/// @database
/// DatabaseClient notes(DatabaseClientBuilder t) => t
///   ..columns(
///     (c) => c
///       ..uuid('id', primary: true)
///       ..uuid(
///         'ownerId',
///         owner: true,
///         references: const Ref(accounts, onDelete: OnChange.cascade),
///       ),
///   );
/// ```
@database
DatabaseClient accounts(DatabaseClientBuilder t) => t
  ..tableName('__accounts__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..text('role')
      ..text('email', nullable: true, collation: 'C')
      ..timestamptz('emailVerifiedAt', nullable: true)
      ..text('phone', nullable: true, collation: 'C')
      ..timestamptz('phoneVerifiedAt', nullable: true)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  )
  ..unique(['role', 'email'])
  ..unique(['role', 'phone']);

/// The table `__credentials__`, the ways into an account: a password, or an
/// identity at Google, Apple or an OpenID Connect provider, stored as
/// `openid:` and the name the role gives it.
///
/// The hash of a password, and the refresh token of Apple sealed under
/// `TOKEN_SECRET` for its account, are a secret, absent from the JSON of
/// its row. An
/// account has one credential per provider, and an identity at a provider
/// opens one account per role: the role of the account is copied here so
/// that the identity is unique within it.
@database
DatabaseClient credentials(DatabaseClientBuilder t) => t
  ..tableName('__credentials__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'accountId',
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('role')
      ..text(
        'provider',
        check: const Check.matches(
          r'^(password|google|apple|openid:[a-z][a-z0-9-]{1,31})$',
        ),
      )
      ..text('subject')
      ..text('secret', nullable: true, secret: true)
      ..timestamptz('updatedAt', defaultsTo: Default.now),
  )
  ..unique(['role', 'provider', 'subject'])
  ..unique(['accountId', 'provider']);

/// The table `__account_devices__`, the devices an account signed in from
/// and the trust each has earned.
///
/// The client names a device with its own identifier, stored as
/// `device_key`; the hash of the trust token is a secret, absent from the
/// JSON of its row.
@database
DatabaseClient devices(DatabaseClientBuilder t) => t
  ..tableName('__account_devices__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'accountId',
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('key', columnName: 'device_key')
      ..text('tokenHash', secret: true)
      ..timestamptz('trustedUntil')
      ..timestamptz('lastSeenAt'),
  )
  ..unique(['accountId', 'key']);

/// The table `__sessions__`, the open sessions, each with the SHA-256 of
/// its current refresh secret, a secret absent from the JSON of its row.
///
/// `authenticatedAt` is when the person last proved who they are on this
/// session, at sign-in; `ip` and `userAgent` are those of the request that
/// opened it, shown to the person so they recognise their sessions, never
/// a proof. Removing the device a session was opened on removes the
/// session.
@database
DatabaseClient sessions(DatabaseClientBuilder t) => t
  ..tableName('__sessions__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'accountId',
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..uuid(
        'deviceId',
        nullable: true,
        references: const Ref(devices, onDelete: OnChange.cascade),
      )
      ..text('refreshHash', secret: true)
      ..timestamptz('createdAt', defaultsTo: Default.now)
      ..timestamptz('authenticatedAt')
      ..timestamptz('refreshedAt')
      ..timestamptz('expiresAt')
      ..text('ip', nullable: true)
      ..text('userAgent', nullable: true),
  )
  ..index(['accountId'])
  ..index(['deviceId'])
  ..index(['expiresAt']);

/// The table `__account_bans__`, the ban in force on an account, at most
/// one each.
///
/// `until` is written even when null, so that a ban for good replaces a
/// ban with an end.
@database
DatabaseClient bans(DatabaseClientBuilder t) => t
  ..tableName('__account_bans__')
  ..columns(
    (c) => c
      ..uuid(
        'accountId',
        primary: true,
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('reason')
      ..timestamptz('until', nullable: true)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  );

/// The table `__pending_tokens__`, the codes and links waiting to be
/// spent, each with the HMAC of its secret, a secret absent from the JSON of
/// its row.
///
/// `target` is the address the token was sent to: a token proves that
/// address only, so it is refused once the account holds another one. A
/// token belongs to a role, and to an account once one exists: the code of
/// a sign-up waiting for its address to be proven has no account yet, and
/// carries in `payload`, a secret column, what the account will be made
/// of.
/// `attempts` counts the wrong secrets presented, and the token is removed
/// at the fifth, so a code cannot be guessed past its own budget whatever
/// the limiter says.
@database
DatabaseClient pendingTokens(DatabaseClientBuilder t) => t
  ..tableName('__pending_tokens__')
  ..columns(
    (c) => c
      ..text('id', primary: true)
      ..uuid(
        'accountId',
        nullable: true,
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('role')
      ..text<TokenPurpose>('purpose')
      ..text('secretHash', secret: true)
      ..text('target', collation: 'C')
      ..text('deviceKey', nullable: true)
      ..text('payload', nullable: true, secret: true)
      ..integer('attempts', defaultsTo: 0)
      ..timestamptz('expiresAt'),
  )
  ..index(['accountId'])
  ..index(['target'])
  ..index(['expiresAt']);

/// The table `__account_totp__`, the authenticator app of an account, one
/// at most.
///
/// The secret is sealed with AES-256-GCM under a key derived from the token
/// secret, bound to its account (`SealedBox`), and absent from the JSON of
/// its row. `confirmedAt` stays null until a first code proves the app holds
/// the secret, and the factor asks nothing at sign-in before that.
/// `lastStep` is the step of the last code accepted: a code is spent once,
/// so one read over a shoulder cannot be replayed within its thirty
/// seconds.
@database
DatabaseClient accountTotp(DatabaseClientBuilder t) => t
  ..tableName('__account_totp__')
  ..columns(
    (c) => c
      ..uuid(
        'accountId',
        primary: true,
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('secret', secret: true)
      ..timestamptz('confirmedAt', nullable: true)
      ..bigint('lastStep', defaultsTo: 0)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  );

/// The table `__recovery_codes__`, the codes that replace a lost
/// authenticator app, each spent once, stored as an HMAC under the token
/// secret, a secret absent from the JSON of its row.
@database
DatabaseClient recoveryCodes(DatabaseClientBuilder t) => t
  ..tableName('__recovery_codes__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'accountId',
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('codeHash', secret: true)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  )
  ..index(['accountId']);

/// The table `__passkeys__`, the passkeys of the accounts, each made on one
/// device or synced by the cloud of its maker.
///
/// `credentialId` is the identifier the authenticator chose, unique among
/// all passkeys; `publicKey` the COSE bytes of its public key, nothing
/// secret; `signCount` the last count it signed, which only grows for a
/// passkey that counts, so a copy of a device key that signs behind the
/// original is noticed.
@database
DatabaseClient passkeys(DatabaseClientBuilder t) => t
  ..tableName('__passkeys__')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'accountId',
        references: const Ref(accounts, onDelete: OnChange.cascade),
      )
      ..text('credentialId', unique: true, collation: 'C')
      ..text('publicKey')
      ..integer('algorithm')
      ..bigint('signCount', defaultsTo: 0)
      ..text('name', nullable: true)
      ..boolean('backedUp', defaultsTo: false)
      ..timestamptz('createdAt', defaultsTo: Default.now)
      ..timestamptz('lastUsedAt', nullable: true),
  )
  ..index(['accountId']);
