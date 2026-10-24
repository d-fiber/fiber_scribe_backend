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

import 'dart:convert';

import 'package:engine/kit.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The journal of `auth`, which names a provider whose discovery document
/// cannot be used.
const Logger _log = Logger('auth');

/// The keys a provider signs its identity tokens with, fetched from it and
/// kept for the time it says.
///
/// The kit of `scribe/core` reads each key set and checks the signatures
/// with it (`ProviderKeys`); this class decides when to fetch. The keys
/// are kept for the time the `Cache-Control` of the key set says,
/// between a minute and a day, and fetched again when a token names a key
/// not seen yet, at most once a minute, so that a flood of forged key
/// identifiers cannot make the server hammer the provider, while a key the
/// provider rotated in is found within a minute. Requests that need the
/// keys at the same moment share one fetch. For an OpenID Connect provider
/// each fetch reads the discovery document first, whose `issuer` must be
/// the configured one exactly and whose `jwks_uri` must be https, and
/// keeps the algorithms of `id_token_signing_alg_values_supported` the
/// provider allows; a document that does not hold is written to the
/// journal and answered as a provider out of reach.
///
/// ```dart
/// final keys = ProviderKeySet(IdentityProvider.google);
/// final current = keys.current ?? await keys.refresh();
/// ```
final class ProviderKeySet {
  /// The keys of [provider], fetched through [client], by default one that
  /// gives up after ten seconds.
  ProviderKeySet(this.provider, {CloudClient? client})
    : _client = client ?? CloudClient(timeout: const Duration(seconds: 10)),
      _algorithms = provider.algorithms;

  /// The provider whose keys these are.
  final IdentityProvider provider;

  /// The largest discovery document or key set read, 256 KiB: a key set
  /// with its certificates weighs a few tens of KiB.
  static const int maxDocumentBytes = 256 * 1024;

  /// The client that fetches the keys.
  final CloudClient _client;

  /// The algorithms accepted now: those of [provider], narrowed to the
  /// ones its discovery document announces.
  Set<String> _algorithms;

  /// The keys last fetched, or null before the first fetch.
  ProviderKeys? _keys;

  /// When [_keys] stop being trusted, from the `Cache-Control` of the
  /// fetch.
  DateTime _keysExpire = DateTime.utc(0);

  /// When the keys were last fetched, which spaces two fetches for an
  /// unknown key by a minute.
  DateTime _lastFetch = DateTime.utc(0);

  /// Whether the last fetch failed, so that a token that needs the keys
  /// within the minute after it is answered as a provider out of reach
  /// rather than as a token that proves nothing.
  bool _lastFetchFailed = false;

  /// The fetch of the keys in progress, which the requests that need them
  /// at the same moment wait for, or null.
  Future<ProviderKeys>? _fetching;

  /// The algorithms a token may be signed with now: those of the
  /// provider, narrowed by its discovery document once it was read.
  Set<String> get algorithms => _algorithms;

  /// Releases the connections of the client.
  void close() => _client.close();

  /// The keys last fetched, or null before the first fetch and once they
  /// expired.
  ProviderKeys? get current => Clock.now().isBefore(_keysExpire) ? _keys : null;

  /// The keys fetched again, for a token that names a key [current] does
  /// not hold, or null when the keys were fetched less than a minute ago.
  ///
  /// Calls at the same moment share one fetch. Throws a [CloudUnavailable]
  /// when the keys cannot be fetched or the discovery document of an
  /// OpenID Connect provider cannot be used, and again for every call in
  /// the minute that follows such a failure: no fetch is tried then, and a
  /// sign-in answered as a wrong token would tell its person to check a
  /// password they never typed.
  Future<ProviderKeys?> refresh() async {
    final fetching = _fetching;
    if (fetching != null) return fetching;
    final now = Clock.now();
    if (now.difference(_lastFetch) < const Duration(minutes: 1)) {
      if (_lastFetchFailed) {
        throw CloudUnavailable(
          'the keys of ${provider.name} could not be fetched a moment ago',
        );
      }
      return null;
    }
    _lastFetch = now;
    final fetch = _fetch(now);
    _fetching = fetch;
    try {
      final keys = await fetch;
      _lastFetchFailed = false;
      return keys;
    } on Object {
      _lastFetchFailed = true;
      rethrow;
    } finally {
      _fetching = null;
    }
  }

  /// The keys the provider publishes now, kept from [now] for the time its
  /// `Cache-Control` says.
  ///
  /// Throws a [CloudUnavailable] when they cannot be fetched, or when the
  /// discovery document of an OpenID Connect provider cannot be used.
  Future<ProviderKeys> _fetch(DateTime now) async {
    final response = await _get(await _keysUri(), 'keys');
    final keys = ProviderKeys.parse(
      utf8.decode(response.bytes, allowMalformed: true),
    );
    _keys = keys;
    _keysExpire = now.add(_maxAge(response.headers['cache-control']));
    return keys;
  }

  /// Where the keys of [provider] are published: its own address for
  /// Google and Apple, the `jwks_uri` of its discovery document for an
  /// OpenID Connect provider, whose algorithms narrow [algorithms].
  ///
  /// Throws a [CloudUnavailable] when the document cannot be fetched,
  /// names another issuer, has no https key set, or announces no
  /// algorithm the provider allows.
  Future<Uri> _keysUri() async {
    final keys = provider.keys;
    if (keys != null) return keys;
    final discovery = provider.discovery!;
    final document = (await _get(discovery, 'discovery document')).json;
    if (document case {
      'issuer': final String issuer,
      'jwks_uri': final String jwks,
      'id_token_signing_alg_values_supported': final List<Object?> announced,
    } when provider.issuers.contains(issuer)) {
      final uri = Uri.tryParse(jwks);
      final allowed = provider.algorithms.where(announced.contains).toSet();
      if (uri != null && isSecureAddress(uri) && allowed.isNotEmpty) {
        _algorithms = allowed;
        return uri;
      }
    }
    _log.warning(
      'identity provider discovery refused',
      fields: {
        'provider': provider.name,
        'reason':
            'the issuer, the https key set or an RS256 or ES256 algorithm '
            'is missing',
      },
    );
    throw CloudUnavailable('the discovery of ${provider.name} is unusable');
  }

  /// The answer of [uri], the [what] of [provider], read up to
  /// [maxDocumentBytes].
  ///
  /// Throws a [CloudUnavailable] for any failure, a refusal included: to a
  /// sign-in, a provider that answers 404 is out of reach all the same.
  Future<CloudResponse> _get(Uri uri, String what) async {
    try {
      final response = await _client.send(
        'GET',
        uri,
        maxBytes: maxDocumentBytes,
      );
      response.ensureSuccess('the ${provider.name} $what');
      return response;
    } on CloudUnavailable {
      rethrow;
    } on CloudException catch (error) {
      throw CloudUnavailable(error.message);
    }
  }

  /// Whether [uri] can be trusted to serve keys or a discovery document:
  /// https, or http on this machine, where the tests serve theirs.
  static bool isSecureAddress(Uri uri) =>
      uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1'));

  /// How long keys served with [cacheControl] stay trusted: its `max-age`,
  /// an hour without one, between a minute and a day.
  static Duration _maxAge(String? cacheControl) {
    final match = RegExp(r'max-age=(\d+)').firstMatch(cacheControl ?? '');
    final seconds = int.tryParse(match?[1] ?? '') ?? 3600;
    return Duration(seconds: seconds.clamp(60, 86400));
  }
}
