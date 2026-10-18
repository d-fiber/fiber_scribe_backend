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

import 'package:scribe/src/clients/valkey/cluster/valkey_cluster.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_pool.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// A client of Valkey, which sends commands and answers their replies,
/// whatever the servers behind its address.
///
/// The cache, the rate limiter, the queues and the realtime bus all talk
/// to Valkey through it, and none of them knows whether the address is one
/// server, a master under Sentinel or a cluster: [ValkeyClient.new] picks
/// the client the address calls for, a [ValkeyPool] or a [ValkeyCluster].
///
/// A reply is decoded as RESP2 describes: a `String`, an `int`, a `List` or
/// `null`. An error Valkey answers throws a [ValkeyCommandFailure], and a
/// connection that breaks or a reply that comes too late a
/// [ValkeyUnavailable]. The server holds one client, `Valkey.client`, that
/// every package shares; a command that blocks gets a client of its own,
/// on [ValkeyUrl.dedicated].
///
/// ```dart
/// final value = await Valkey.client.command(['GET', 'key']);
/// final replies = await Valkey.client.pipeline([
///   ['INCR', 'visits'],
///   ['EXPIRE', 'visits', 60],
/// ]);
/// ```
abstract interface class ValkeyClient {
  /// The client of [url]: a [ValkeyCluster] for a `+cluster` address, a
  /// [ValkeyPool] for any other.
  factory ValkeyClient(ValkeyUrl url) => switch (url.topology) {
    ValkeyTopology.cluster => ValkeyCluster(url),
    ValkeyTopology.server || ValkeyTopology.sentinel => ValkeyPool(url),
  };

  /// Where the connections go.
  ValkeyUrl get url;

  /// Sends [command] and answers its reply.
  Future<Object?> command(List<Object> command);

  /// Sends every one of [commands] without waiting between them, and
  /// answers their replies in order.
  ///
  /// The commands that touch the same key run in the order of the list,
  /// on one connection, in one round trip to each server they reach. A
  /// command that fails makes the returned future fail; the others have
  /// still run. It is no transaction: another client's command may run
  /// between two of them.
  Future<List<Object?>> pipeline(List<List<Object>> commands);

  /// Closes every connection; every command afterwards throws a
  /// [StateError].
  Future<void> close();
}
