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

/// The clients of scribe that its own tests reach and a project does not:
/// the Postgres client behind `DatabaseCapability`, Valkey, the signed
/// calls to AWS and Google, and the drivers built on them.
///
/// `package:fiber_scribe_backend` keeps them internal, so that a project reaches a service
/// only through its capability; the tests of scribe exercise the clients
/// themselves, and import this library beside `package:fiber_scribe_backend/fiber_scribe_backend.dart`.
library;

export 'package:fiber_scribe_backend/src/capabilities/primitives/queue/brokers/valkey_broker.dart' show ValkeyBroker;
export 'package:fiber_scribe_backend/src/capabilities/storage/cache/drivers/valkey_cache_store.dart'
    show ValkeyCacheStore;
export 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_credential_chain.dart' show AwsCredentialChain;
export 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_credentials.dart' show AwsCredentials;
export 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_signer.dart' show AwsSigner;
export 'package:fiber_scribe_backend/src/clients/cloud/google/google_service_account.dart' show GoogleServiceAccount;
export 'package:fiber_scribe_backend/src/clients/cloud/http/cloud_client.dart' show CloudClient, CloudResponse;
export 'package:fiber_scribe_backend/src/clients/cloud/http/cloud_exception.dart'
    show CloudException, CloudRefusal, CloudTimeout, CloudUnavailable;
export 'package:fiber_scribe_backend/src/clients/postgres/connection/database_url.dart' show DatabaseUrl;
export 'package:fiber_scribe_backend/src/clients/postgres/database/database.dart' show Postgres;
export 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_client.dart' show ValkeyClient;
export 'package:fiber_scribe_backend/src/clients/valkey/valkey.dart' show Valkey;
export 'package:fiber_scribe_backend/src/clients/valkey/valkey_exception.dart'
    show ValkeyCommandFailure, ValkeyException, ValkeyUnavailable;
