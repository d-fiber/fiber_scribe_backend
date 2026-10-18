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

import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The address of the broker, read from `QUEUE_URL`, whose scheme picks the
/// driver.
///
/// A project moves from a VPS to Google Cloud or AWS by changing an
/// address, never code. The scheme of that address is the only place the
/// broker is chosen, and an address that cannot work stops the server at
/// start-up rather than at the first push.
///
/// It has three cases, one per target, sealed so that `QueueCapability.brokerFor`
/// covers each of them:
///
/// ```text
/// valkey://:password@queue:6379              the VPS, Valkey Streams
/// pubsub://my-project                       Google Cloud
/// sqs://eu-west-3                           AWS
/// ```
///
/// Every case takes a `prefix`, at most 16 lowercase letters, digits or
/// dashes, put before every queue name at the broker and before every key
/// the queues keep in Valkey (`QueueKeys`), so that two environments can
/// share a project, an account or a Valkey. Pub/Sub and SQS take two more
/// parameters: `create=true` lets the driver create a queue that does not
/// exist, for development and emulators; `emulator` (Pub/Sub, `host:port`)
/// and `endpoint` (SQS, a full address) point the driver at a local
/// stand-in.
///
/// `QueueCapability.open` parses it; a test parses one to build a broker.
///
/// ```dart
/// final url = QueueUrl.parse(
///   'sqs://us-east-1?endpoint=http://127.0.0.1:59400&create=true',
/// );
/// final broker = QueueCapability.brokerFor(url); // an SqsBroker on the emulator
/// ```
sealed class QueueUrl {
  /// The common base of the three cases.
  const QueueUrl();

  /// The address in [raw].
  ///
  /// Throws a [ConfigurationError] naming `QUEUE_URL` when it is not usable.
  /// The message never quotes the address, which may hold a password.
  ///
  /// Every scheme of an address of Valkey goes to [ValkeyUrl.parse], the
  /// `+sentinel` and `+cluster` forms included, whose list of hosts is not
  /// a URI, and the prefix is the one [ValkeyUrl.prefix] reads.
  factory QueueUrl.parse(String raw) {
    final separator = raw.indexOf('://');
    if (separator > 0 && ValkeyUrl.speaks(raw.substring(0, separator))) {
      final valkey = ValkeyUrl.parse(raw, variable: _variable);
      return ValkeyQueueUrl(valkey, prefix: valkey.prefix);
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) {
      throw ConfigurationError.invalid(_variable, 'a broker address');
    }
    return switch (uri.scheme) {
      'pubsub' => PubSubQueueUrl._fromUri(uri),
      'sqs' => SqsQueueUrl._fromUri(uri),
      _ => throw ConfigurationError.unsupportedScheme(
        _variable,
        'valkey://, valkeys://, redis://, rediss://, one of them followed '
        'by +sentinel or +cluster, pubsub:// or sqs://',
      ),
    };
  }

  /// What every queue name and every queue key in Valkey starts with,
  /// empty when the address has no `prefix`.
  String get prefix;

  /// The variable every error names.
  static const String _variable = 'QUEUE_URL';

  /// The prefixes allowed: 16 characters at most, so that a prefixed name
  /// stays within the 80 characters SQS accepts.
  static final RegExp _prefix = RegExp(r'^[a-z0-9-]{0,16}$');

  /// The `prefix` parameter of [uri], empty when absent.
  ///
  /// Throws a [ConfigurationError] for a prefix [_prefix] refuses.
  static String _readPrefix(Uri uri) {
    final prefix = uri.queryParameters['prefix'] ?? '';
    if (!_prefix.hasMatch(prefix)) {
      throw ConfigurationError.invalid(
        _variable,
        'a prefix of at most 16 lowercase letters, digits or dashes',
      );
    }
    return prefix;
  }

  /// Whether the `create` parameter of [uri] is `true`, false when absent.
  ///
  /// Throws a [ConfigurationError] for any value but `true` or `false`.
  static bool _readCreate(Uri uri) => switch (uri.queryParameters['create']) {
    null || 'false' => false,
    'true' => true,
    _ => throw ConfigurationError.invalid(
      _variable,
      'create=true or create=false',
    ),
  };
}

/// A broker on Valkey Streams, the case for the VPS.
final class ValkeyQueueUrl extends QueueUrl {
  /// The broker at [valkey], whose streams start with [prefix].
  const ValkeyQueueUrl(this.valkey, {this.prefix = ''});

  /// The address of Valkey.
  final ValkeyUrl valkey;

  @override
  final String prefix;
}

/// A broker on Google Cloud Pub/Sub.
final class PubSubQueueUrl extends QueueUrl {
  /// The broker of [project], with the parameters [QueueUrl] lists.
  const PubSubQueueUrl._({
    required this.project,
    required this.create,
    required this.prefix,
    this.emulator,
  });

  /// The case [uri] describes, `pubsub://<project>`.
  ///
  /// Throws a [ConfigurationError] when the host is not a Google Cloud
  /// project identifier: 6 to 30 lowercase letters, digits or dashes,
  /// starting with a letter.
  factory PubSubQueueUrl._fromUri(Uri uri) {
    if (!RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(uri.host)) {
      throw ConfigurationError.invalid(
        QueueUrl._variable,
        'pubsub://<project>, with a Google Cloud project identifier',
      );
    }
    return PubSubQueueUrl._(
      project: uri.host,
      create: QueueUrl._readCreate(uri),
      prefix: QueueUrl._readPrefix(uri),
      emulator: uri.queryParameters['emulator'],
    );
  }

  /// The Google Cloud project that holds the topics.
  final String project;

  /// Whether a missing topic or subscription is created.
  final bool create;

  @override
  final String prefix;

  /// The `host:port` of an emulator, reached in plain HTTP without a token,
  /// or `null` for Pub/Sub itself.
  final String? emulator;
}

/// A broker on Amazon SQS.
final class SqsQueueUrl extends QueueUrl {
  /// The broker in [region], called at [endpoint], with the parameters
  /// [QueueUrl] lists.
  const SqsQueueUrl._({
    required this.region,
    required this.endpoint,
    required this.create,
    required this.prefix,
  });

  /// The case [uri] describes, `sqs://<region>`.
  ///
  /// Throws a [ConfigurationError] when the host is not a region such as
  /// `eu-west-3`, or the `endpoint` parameter is not an http or https
  /// address.
  factory SqsQueueUrl._fromUri(Uri uri) {
    if (!RegExp(r'^[a-z]{2}(-[a-z]+)+-\d$').hasMatch(uri.host)) {
      throw ConfigurationError.invalid(
        QueueUrl._variable,
        'sqs://<region>, such as sqs://eu-west-3',
      );
    }
    final endpoint = uri.queryParameters['endpoint'];
    final parsed = endpoint == null
        ? Uri.https('sqs.${uri.host}.amazonaws.com', '/')
        : Uri.tryParse(endpoint);
    if (parsed == null ||
        !parsed.isScheme('http') && !parsed.isScheme('https')) {
      throw ConfigurationError.invalid(
        QueueUrl._variable,
        'an http(s) endpoint',
      );
    }
    return SqsQueueUrl._(
      region: uri.host,
      endpoint: parsed,
      create: QueueUrl._readCreate(uri),
      prefix: QueueUrl._readPrefix(uri),
    );
  }

  /// The region of the queues, such as `eu-west-3`.
  final String region;

  /// Where the calls are sent: SQS in [region], or a local stand-in.
  final Uri endpoint;

  /// Whether a missing queue is created.
  final bool create;

  @override
  final String prefix;
}
