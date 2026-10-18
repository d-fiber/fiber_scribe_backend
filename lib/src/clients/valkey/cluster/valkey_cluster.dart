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

import 'dart:async';
import 'dart:math';

import 'package:scribe/src/clients/valkey/cluster/key_slot.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_pool.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// Where one command of a pipeline goes: the node, and whether `ASKING`
/// precedes it because the node answered `ASK` for it.
typedef _Target = ({ValkeyNode node, bool asking});

/// A redirection a node answered for one command: `MOVED` when its slot
/// belongs to another node for good, `ASK` when its key is migrating and
/// only this command goes to the other node.
typedef _Redirect = ({bool moved, int slot, ValkeyNode node});

/// The outcome of one command sent to a node: its reply, or the error it
/// failed with.
typedef _Outcome = ({Object? reply, Object? error});

/// The [ValkeyClient] of a `+cluster` address, which sends each command to
/// the node that owns its keys.
///
/// A cluster spreads its keys over several nodes, each owning a share of
/// the 16384 hash slots ([keySlot]), and a node answers only for its own
/// slots. A client that sends every command to one node gets a `MOVED`
/// error for most keys; this one keeps the map of which node owns which
/// slot, read with `CLUSTER SLOTS`, and sends each command where it
/// belongs, with a pool of connections per node ([ValkeyPool]).
///
/// The map is read before the first command, from the nodes of the
/// address in turn, and read again whenever a node answers `MOVED`, which
/// means a slot moved, or a node stops answering, which may mean a
/// failover. The command that got `MOVED` is sent again to the node the
/// error names, and one that got `ASK`, while its slot migrates, to the
/// node it names after an `ASKING`, up to [maxRedirects] times. Both errors
/// mean the node did not run the command, so sending it again cannot run
/// it twice. A node named by a redirection or by `CLUSTER SLOTS` receives
/// the credentials of the address, so the client goes only to a node
/// [ValkeyUrl.trusts]: a redirection elsewhere fails its command with a
/// [ValkeyUnavailable], and a range owned elsewhere stays unowned.
///
/// A pipeline is split by node: the commands of each node go together on
/// one connection, in the order of the list, so two commands on one key
/// keep their order, and the replies come back in the order of the list.
/// A command whose keys fall in several slots, or that acts on one node
/// such as `SCAN`, is refused by [commandSlot] before anything is sent.
///
/// ```dart
/// final cluster = ValkeyClient(
///   ValkeyUrl.parse('valkeys+cluster://:secret@node1.example.com:6379'),
/// );
/// await cluster.command(['SET', '{user:42}:name', 'Ada']);
/// await cluster.command(['MGET', '{user:42}:name', '{user:42}:mail']);
/// ```
final class ValkeyCluster implements ValkeyClient {
  /// A client of the cluster [url] lists some nodes of.
  ValkeyCluster(this.url);

  @override
  final ValkeyUrl url;

  /// How many times one command follows a `MOVED` or an `ASK`, 5: a slot
  /// moves once per resharding step, so a longer chain is a cluster whose
  /// nodes disagree, which the error reports.
  static const int maxRedirects = 5;

  /// The node that owns each slot, or null for a slot no node announced.
  final List<ValkeyNode?> _owners = List.filled(slotCount, null);

  /// The nodes that own at least one slot, each once.
  List<ValkeyNode> _nodes = const [];

  /// The pool of each node this client has talked to.
  final Map<ValkeyNode, ValkeyPool> _pools = {};

  /// The nodes whose pool the last reading of the map found owning no
  /// slot, which the next reading closes if they still own none.
  ///
  /// Closing at the first reading would fail the commands in flight on
  /// it: a node that answered `MOVED` towards another one triggers a
  /// reading at once, while the command it redirected is still on its
  /// way to a node the map may not list yet.
  Set<ValkeyNode> _unowned = const {};

  /// The reading of the map under way, shared by every command that
  /// waits for it, or null.
  Future<void>? _refreshing;

  /// Whether the map was read at least once.
  bool _mapped = false;

  /// Whether [close] ran, after which every command throws.
  bool _closed = false;

  /// The source of the node a command without key goes to.
  final Random _random = Random();

  /// Sends [command] to the node that owns its keys and answers its reply.
  ///
  /// Throws a [ValkeyCommandFailure] when its keys fall in several slots or
  /// it acts on one node ([commandSlot]).
  @override
  Future<Object?> command(List<Object> command) async =>
      (await pipeline([command])).single;

  @override
  Future<List<Object?>> pipeline(List<List<Object>> commands) async {
    if (_closed) throw StateError('The Valkey client is closed.');
    if (commands.isEmpty) return const [];
    final slots = [for (final command in commands) commandSlot(command)];
    if (!_mapped) await _refresh();
    final keyed = slots.nonNulls.firstOrNull;
    final fallback = keyed == null ? _anyNode() : _ownerOf(keyed);
    final replies = List<Object?>.filled(commands.length, null);
    Object? failure;
    var targets = <int, _Target>{
      for (final (index, slot) in slots.indexed)
        index: (
          node: slot == null ? fallback : _ownerOf(slot),
          asking: false,
        ),
    };
    for (var round = 0; targets.isNotEmpty; round++) {
      final outcomes = await _sendAll(commands, targets);
      final redirected = <int, _Target>{};
      for (final MapEntry(key: index, value: outcome) in outcomes.entries) {
        final error = outcome.error;
        final redirect = _redirectOf(error, targets[index]!.node);
        if (error == null) {
          replies[index] = outcome.reply;
        } else if (redirect != null && !url.trusts(redirect.node)) {
          failure ??= ValkeyUnavailable(
            'a node of the cluster redirected to ${redirect.node.host}:'
            '${redirect.node.port}, outside the network of the address',
          );
        } else if (redirect != null && round < maxRedirects) {
          if (redirect.moved) _owners[redirect.slot] = redirect.node;
          redirected[index] = (node: redirect.node, asking: !redirect.moved);
        } else {
          failure ??= error;
        }
        if (redirect?.moved ?? error is ValkeyUnavailable) _refreshLater();
      }
      targets = redirected;
    }
    if (failure != null) return Future.error(failure);
    return replies;
  }

  @override
  Future<void> close() async {
    _closed = true;
    final pools = _pools.values.toList();
    _pools.clear();
    await Future.wait([for (final pool in pools) pool.close()]);
  }

  /// Sends each command of [commands] that [targets] names to its target,
  /// one pipeline per node, and answers the outcome of each by its index.
  Future<Map<int, _Outcome>> _sendAll(
    List<List<Object>> commands,
    Map<int, _Target> targets,
  ) async {
    final byNode = <ValkeyNode, List<int>>{};
    for (final MapEntry(key: index, value: target) in targets.entries) {
      (byNode[target.node] ??= []).add(index);
    }
    final outcomes = <int, _Outcome>{};
    await Future.wait([
      for (final MapEntry(key: node, value: indices) in byNode.entries)
        _sendTo(node, [
          for (final index in indices) (index, targets[index]!.asking),
        ], commands).then(outcomes.addAll),
    ]);
    return outcomes;
  }

  /// Sends the commands at [indices] of [commands] to [node] on one
  /// connection, each after an `ASKING` when its flag says so, and answers
  /// the outcome of each by its index; a node that cannot be reached
  /// fails each of them with the same error.
  Future<Map<int, _Outcome>> _sendTo(
    ValkeyNode node,
    List<(int, bool)> indices,
    List<List<Object>> commands,
  ) async {
    final List<Future<Object?>> replies;
    try {
      replies = await _pool(node).send([
        for (final (index, asking) in indices) ...[
          if (asking) const ['ASKING'],
          commands[index],
        ],
      ]);
    } on Object catch (error) {
      return {
        for (final (index, _) in indices) index: (reply: null, error: error),
      };
    }
    final settled = await Future.wait([
      for (final reply in replies)
        reply.then<_Outcome>(
          (value) => (reply: value, error: null),
          onError: (Object error) => (reply: null, error: error),
        ),
    ]);
    final outcomes = <int, _Outcome>{};
    var at = 0;
    for (final (index, asking) in indices) {
      if (asking) at++;
      outcomes[index] = settled[at++];
    }
    return outcomes;
  }

  /// The pool of [node], opened on its first use.
  ///
  /// Throws a [StateError] once this client is closed, so that a command
  /// still in flight does not open a pool nobody closes.
  ValkeyPool _pool(ValkeyNode node) {
    if (_closed) throw StateError('The Valkey client is closed.');
    return _pools[node] ??= ValkeyPool(url.at(node));
  }

  /// The node that owns [slot], or any node when the map has none for it,
  /// which redirects the command if it is not the owner.
  ValkeyNode _ownerOf(int slot) => _owners[slot] ?? _anyNode();

  /// A node for a command without key: one of the owners, at random, or
  /// the first node of the address before the map names any.
  ValkeyNode _anyNode() =>
      _nodes.isEmpty ? url.nodes.first : _nodes[_random.nextInt(_nodes.length)];

  /// The redirection [error] carries, answered by [asked], or null when it
  /// is not a `MOVED` or an `ASK`.
  ///
  /// The node is written `host:port`; an empty host stands for the host
  /// of [asked], as a node that does not know its own name writes it.
  static _Redirect? _redirectOf(Object? error, ValkeyNode asked) {
    if (error is! ValkeyCommandFailure) return null;
    final parts = error.message.split(' ');
    if (parts.length != 3) return null;
    final moved = parts[0] == 'MOVED';
    if (!moved && parts[0] != 'ASK') return null;
    final slot = int.tryParse(parts[1]) ?? -1;
    final colon = parts[2].lastIndexOf(':');
    final port = int.tryParse(parts[2].substring(colon + 1)) ?? 0;
    if (slot < 0 || slot >= slotCount || colon < 0 || port <= 0) return null;
    final host = parts[2].substring(0, colon);
    return (
      moved: moved,
      slot: slot,
      node: (host: host.isEmpty ? asked.host : host, port: port),
    );
  }

  /// Reads the map again in the background, once any reading under way
  /// is done; a failure is left to the next command, which reads it again.
  void _refreshLater() => _refresh().ignore();

  /// Reads the map of slots, or waits for the reading under way.
  Future<void> _refresh() =>
      _refreshing ??= _readMap().whenComplete(() => _refreshing = null);

  /// Asks the known owners, then the nodes of the address, for
  /// `CLUSTER SLOTS` until one answers, and replaces the map with its
  /// answer.
  ///
  /// The pools of nodes that owned no slot at two readings in a row are
  /// closed. Throws a
  /// [ValkeyUnavailable] when no node answers, with the reason of the
  /// last.
  Future<void> _readMap() async {
    final candidates = {..._nodes, ...url.nodes};
    Object? last;
    for (final node in candidates) {
      try {
        _apply(node, await _pool(node).command(['CLUSTER', 'SLOTS']));
        _mapped = true;
        return;
      } on ValkeyException catch (error) {
        last = error;
      }
    }
    throw ValkeyUnavailable(
      'no node of the cluster answered CLUSTER SLOTS: $last',
    );
  }

  /// Replaces the map with [reply], the answer of [asked] to
  /// `CLUSTER SLOTS`, and closes the pools of nodes that owned no slot at
  /// the previous reading either.
  ///
  /// Each range of the reply is `[start, end, [host, port, ...], ...]`,
  /// the master first. An empty or null host stands for the host of
  /// [asked]; a `?` host, a node whose address is unknown, and a host
  /// [ValkeyUrl.trusts] refuses leave their range unowned, and its
  /// commands are redirected from wherever they land. Throws a [ValkeyUnavailable] when the reply is not such a list.
  void _apply(ValkeyNode asked, Object? reply) {
    if (reply is! List) {
      throw const ValkeyUnavailable('CLUSTER SLOTS answered no list');
    }
    final owners = List<ValkeyNode?>.filled(slotCount, null);
    for (final range in reply) {
      if (range case [
        final int start,
        final int end,
        [final Object? host, final int port, ...],
        ...,
      ] when start >= 0 && start <= end && end < slotCount && host != '?') {
        final name = host is String && host.isNotEmpty ? host : asked.host;
        final owner = (host: name, port: port);
        if (url.trusts(owner)) owners.fillRange(start, end + 1, owner);
      }
    }
    _owners.setAll(0, owners);
    final kept = owners.nonNulls.toSet();
    _nodes = List.unmodifiable(kept);
    final unowned = _pools.keys.where((n) => !kept.contains(n)).toSet();
    for (final node in unowned.intersection(_unowned)) {
      _pools.remove(node)!.close().ignore();
    }
    _unowned = unowned.difference(_unowned);
  }
}
