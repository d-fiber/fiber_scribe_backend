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

/// `ValkeyClient`, the client of Valkey every capability of scribe talks
/// through, whatever the servers behind its address.
///
/// It is the client in Rust that `package:engine` reaches: a pool of
/// pipelined connections to one server or to the master the Sentinels
/// name, or the client of a cluster, which sends each command to the node
/// of its slot. Each command waits in Rust, and its reply comes back
/// through the mailbox of the isolate. The cache, the rate limiter, the
/// queues and the realtime bus share `Valkey.client`; a command that blocks
/// gets a client of its own, on `ValkeyUrl.dedicated`.
///
/// ```dart
/// final value = await Valkey.client.command(['GET', 'key']);
/// final replies = await Valkey.client.pipeline([
///   ['INCR', 'visits'],
///   ['EXPIRE', 'visits', 60],
/// ]);
/// ```
library;

export 'package:engine/services.dart' show ValkeyClient;
