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

import 'package:scribe/src/clients/postgres/evolution/migrations/migration.dart';

/// The migrations of the tables of `auth`, which `AuthCapability.open`
/// registers under the owner `auth` and the server applies at start-up.
///
/// They create what the `scribe.yaml` beside them declares, which the
/// server compares with the database once they ran. Their owner, their
/// names and their SQL never change once published, since a database traces them in
/// `__migrations__`: a database already migrated under the owner `auth` is
/// up to date and keeps its accounts. A change of a table is a migration
/// added at the end, never an edit of one already applied.
///
/// Every table hangs on `__accounts__` with `ON DELETE CASCADE`, so
/// deleting an account removes its credentials, devices, sessions, bans and
/// pending tokens.
const List<Migration> authMigrations = [
  Migration('create_accounts', r'''
CREATE TABLE __accounts__ (
  id uuid PRIMARY KEY,
  role text NOT NULL,
  email text COLLATE "C",
  email_verified_at timestamptz,
  phone text COLLATE "C",
  phone_verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX __accounts___role_email ON __accounts__ (role, email);
CREATE UNIQUE INDEX __accounts___role_phone ON __accounts__ (role, phone);

CREATE TABLE __credentials__ (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES __accounts__ (id) ON DELETE CASCADE,
  role text NOT NULL,
  provider text NOT NULL CHECK (
    provider ~ '^(password|google|apple|openid:[a-z][a-z0-9-]{1,31})$'
  ),
  subject text NOT NULL,
  secret text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (role, provider, subject),
  UNIQUE (account_id, provider)
);

CREATE TABLE __account_devices__ (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES __accounts__ (id) ON DELETE CASCADE,
  device_key text NOT NULL,
  token_hash text NOT NULL,
  trusted_until timestamptz NOT NULL,
  last_seen_at timestamptz NOT NULL,
  UNIQUE (account_id, device_key)
);

CREATE TABLE __sessions__ (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES __accounts__ (id) ON DELETE CASCADE,
  device_id uuid REFERENCES __account_devices__ (id) ON DELETE CASCADE,
  refresh_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  authenticated_at timestamptz NOT NULL,
  refreshed_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  ip text,
  user_agent text
);
CREATE INDEX __sessions___account_id ON __sessions__ (account_id);
CREATE INDEX __sessions___device_id ON __sessions__ (device_id);
CREATE INDEX __sessions___expires_at ON __sessions__ (expires_at);

CREATE TABLE __account_bans__ (
  account_id uuid PRIMARY KEY REFERENCES __accounts__ (id) ON DELETE CASCADE,
  reason text NOT NULL,
  until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE __pending_tokens__ (
  id text PRIMARY KEY,
  account_id uuid REFERENCES __accounts__ (id) ON DELETE CASCADE,
  role text NOT NULL,
  purpose text NOT NULL CHECK (purpose IN (
    'signIn', 'passwordReset', 'emailVerification', 'signUp', 'emailSignIn',
    'phoneSignIn', 'phoneSignUp', 'reauthentication', 'emailChange',
    'phoneChange', 'secondFactor', 'mfaEnrollment', 'passkeyRegistration',
    'passkeySignIn', 'providerNonce'
  )),
  secret_hash text NOT NULL,
  target text COLLATE "C" NOT NULL,
  device_key text,
  payload text,
  attempts integer NOT NULL DEFAULT 0,
  expires_at timestamptz NOT NULL
);
CREATE INDEX __pending_tokens___account_id ON __pending_tokens__ (account_id);
CREATE INDEX __pending_tokens___target ON __pending_tokens__ (target);
CREATE INDEX __pending_tokens___expires_at ON __pending_tokens__ (expires_at);

CREATE TABLE __account_totp__ (
  account_id uuid PRIMARY KEY REFERENCES __accounts__ (id) ON DELETE CASCADE,
  secret text NOT NULL,
  confirmed_at timestamptz,
  last_step bigint NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE __recovery_codes__ (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES __accounts__ (id) ON DELETE CASCADE,
  code_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX __recovery_codes___account_id ON __recovery_codes__ (account_id);

CREATE TABLE __passkeys__ (
  id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES __accounts__ (id) ON DELETE CASCADE,
  credential_id text COLLATE "C" NOT NULL UNIQUE,
  public_key text NOT NULL,
  algorithm integer NOT NULL,
  sign_count bigint NOT NULL DEFAULT 0,
  name text,
  backed_up boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz
);
CREATE INDEX __passkeys___account_id ON __passkeys__ (account_id);
'''),
];
