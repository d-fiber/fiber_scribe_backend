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

import 'dart:io';

import 'package:scribe/src/clients/cloud/aws/aws_credentials.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/clients/cloud/http/renewing_value.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// Finds the AWS credentials of this process, and renews them before they
/// expire.
///
/// It looks, in this order:
///
/// 1. at `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, with
///    `AWS_SESSION_TOKEN` when they are temporary;
/// 2. at the credentials endpoint of the container, which ECS, Fargate and
///    App Runner announce through `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI`
///    or `AWS_CONTAINER_CREDENTIALS_FULL_URI`.
///
/// The second is what production uses: the role of the container, and no
/// key written anywhere. The instance metadata service of EC2 is not read,
/// so a server on a bare EC2 machine passes its keys through the variables
/// of the first source.
///
/// A caller keeps one chain for the life of the process and asks it for
/// credentials before each signature, since [current] answers from memory
/// until the set is about to expire.
///
/// ```dart
/// final chain = AwsCredentialChain();
/// final credentials = await chain.current();
/// final headers = const AwsSigner(region: 'eu-west-3', service: 'sqs').sign(
///   method: 'POST',
///   uri: uri,
///   headers: {'content-type': 'application/x-amz-json-1.0'},
///   payloadHash: AwsSigner.hash(body),
///   credentials: credentials,
///   at: Clock.now(),
/// );
/// ```
final class AwsCredentialChain {
  /// A chain reading [environment], calling endpoints through [client].
  AwsCredentialChain({Map<String, String>? environment, CloudClient? client})
    : this._(_Variables(environment ?? Platform.environment), client);

  /// A chain over [variables], whose sources are read in order.
  AwsCredentialChain._(_Variables variables, CloudClient? client)
    : _client = client ?? CloudClient(),
      _sources = [
        _EnvironmentSource(variables),
        _ContainerSource(variables),
      ] {
    _credentials = RenewingValue(_resolve, renewal: renewal);
  }

  /// How long before their expiration credentials are renewed.
  ///
  /// The endpoint hands out new credentials well before the old ones expire,
  /// so asking five minutes early never meets the same set twice.
  static const Duration renewal = Duration(minutes: 5);

  /// The client that calls the credentials endpoint of the container.
  final CloudClient _client;

  /// Where credentials are looked for, in order.
  final List<_CredentialSource> _sources;

  /// The credentials found last, renewed before they expire.
  late final RenewingValue<AwsCredentials> _credentials;

  /// Valid credentials, renewed when they are about to expire.
  ///
  /// Callers that arrive while a renewal is under way wait for that one
  /// instead of starting their own. Throws a [ConfigurationError] when no
  /// source holds credentials, and a [CloudUnavailable] when the endpoint of
  /// the container does not answer.
  Future<AwsCredentials> current() => _credentials.current();

  /// Releases the connections of the client.
  void close() => _client.close();

  /// The credentials of the first source that holds them, with their
  /// expiration.
  Future<ExpiringValue<AwsCredentials>> _resolve() async {
    for (final source in _sources) {
      if (await source.resolve(_client) case final credentials?) {
        return (value: credentials, expiration: credentials.expiration);
      }
    }
    throw ConfigurationError.missing(
      'AWS_CONTAINER_CREDENTIALS_RELATIVE_URI or AWS_ACCESS_KEY_ID',
    );
  }
}

/// The variables the sources read, the process environment unless a test
/// passes its own.
extension type const _Variables(Map<String, String> _values) {
  /// The variable [name], or null when it is missing or empty.
  String? operator [](String name) {
    final value = _values[name];
    return value == null || value.isEmpty ? null : value;
  }
}

/// A place AWS credentials can come from, asked in order by the chain.
sealed class _CredentialSource {
  /// A source reading [_variables].
  const _CredentialSource(this._variables);

  /// The variables this source reads.
  final _Variables _variables;

  /// The credentials this source holds, or null when it holds none.
  ///
  /// [client] calls an endpoint, for a source that has one.
  Future<AwsCredentials?> resolve(CloudClient client);
}

/// The credentials of `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, with
/// `AWS_SESSION_TOKEN` when they are temporary.
final class _EnvironmentSource extends _CredentialSource {
  /// The source of the key variables of the variables given.
  const _EnvironmentSource(super._variables);

  @override
  Future<AwsCredentials?> resolve(CloudClient client) async {
    final id = _variables['AWS_ACCESS_KEY_ID'];
    final secret = _variables['AWS_SECRET_ACCESS_KEY'];
    if (id == null || secret == null) return null;
    return AwsCredentials(
      accessKeyId: id,
      secretAccessKey: secret,
      sessionToken: _variables['AWS_SESSION_TOKEN'],
    );
  }
}

/// The credentials of the container role, fetched from the endpoint ECS,
/// Fargate and App Runner announce through
/// `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI` or
/// `AWS_CONTAINER_CREDENTIALS_FULL_URI`, with a five-second timeout.
final class _ContainerSource extends _CredentialSource {
  /// The source of the endpoint variables of the variables given.
  const _ContainerSource(super._variables);

  /// The link-local address of the endpoint in ECS and Fargate.
  static const String _containerHost = '169.254.170.2';

  @override
  Future<AwsCredentials?> resolve(CloudClient client) async {
    final uri = _endpoint();
    if (uri == null) return null;
    final response = await client.send(
      'GET',
      uri,
      headers: {
        if (await _authorization() case final token?) 'authorization': token,
      },
      timeout: const Duration(seconds: 5),
    );
    response.ensureSuccess('the AWS credentials endpoint');
    final body = response.json! as Map<String, Object?>;
    return AwsCredentials(
      accessKeyId: body['AccessKeyId']! as String,
      secretAccessKey: body['SecretAccessKey']! as String,
      sessionToken: body['Token'] as String?,
      expiration: switch (body['Expiration']) {
        final String value => DateTime.parse(value).toUtc(),
        _ => null,
      },
    );
  }

  /// The address of the endpoint, or null when neither variable is set.
  Uri? _endpoint() {
    if (_variables['AWS_CONTAINER_CREDENTIALS_RELATIVE_URI']
        case final relative?) {
      return _checkedRelativeUri(relative);
    }
    return switch (_variables['AWS_CONTAINER_CREDENTIALS_FULL_URI']) {
      final full? => _checkedFullUri(full),
      null => null,
    };
  }

  /// The address of the endpoint at [relative] on the link-local host of
  /// ECS, refused unless [relative] is a path.
  ///
  /// The value is appended to `http://169.254.170.2`, so one that starts
  /// with `@host` or `:port@host` would move the request, and the token of
  /// the container with it, to another host. The AWS SDKs build the
  /// address the same way and read only a path.
  Uri _checkedRelativeUri(String relative) {
    final uri = relative.startsWith('/')
        ? Uri.tryParse('http://$_containerHost$relative')
        : null;
    if (uri == null || uri.host != _containerHost || uri.hasPort) {
      throw ConfigurationError.invalid(
        'AWS_CONTAINER_CREDENTIALS_RELATIVE_URI',
        'a path starting with /',
      );
    }
    return uri;
  }

  /// The full address of the endpoint, refused unless it stays on the
  /// machine or uses TLS.
  ///
  /// An address taken from the environment would otherwise send the token
  /// of the container in the clear to any host an attacker could write
  /// there. The rule is the one the AWS SDKs apply.
  Uri _checkedFullUri(String raw) {
    final uri = Uri.tryParse(raw);
    final allowed =
        uri != null &&
        (uri.scheme == 'https' ||
            (uri.scheme == 'http' && _isLocalHost(uri.host)));
    if (!allowed) {
      throw ConfigurationError.invalid(
        'AWS_CONTAINER_CREDENTIALS_FULL_URI',
        'an https address, or an http address on the machine itself',
      );
    }
    return uri;
  }

  /// Whether [host] stays on the machine: a loopback address, `localhost`,
  /// or one of the link-local addresses of the ECS and EKS endpoints.
  static bool _isLocalHost(String host) {
    final address = InternetAddress.tryParse(host);
    if (address == null) return host == 'localhost';
    return address.isLoopback ||
        host == _containerHost ||
        host == '169.254.170.23' ||
        host == 'fd00:ec2::23';
  }

  /// The authorization token the endpoint asks for, read from the file
  /// `AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE` names or from
  /// `AWS_CONTAINER_AUTHORIZATION_TOKEN`, or null when neither is set.
  Future<String?> _authorization() async {
    final file = _variables['AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE'];
    if (file != null) return (await File(file).readAsString()).trim();
    return _variables['AWS_CONTAINER_AUTHORIZATION_TOKEN'];
  }
}
