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

import 'package:engine/kit.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/process/config/kit_address.dart';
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
extension type QueueUrl._(QueueAddress _address) implements QueueAddress {
  /// The address in [raw].
  ///
  /// Throws a [ConfigurationError] naming `QUEUE_URL` when it is not usable.
  /// The message never quotes the address, which may hold a password.
  ///
  /// Every scheme of an address of Valkey is read as [ValkeyUrl.parse]
  /// reads one, the `+sentinel` and `+cluster` forms included, and the
  /// prefix is the one [ValkeyUrl.prefix] reads. Pub/Sub and SQS are read
  /// by the kit, so that a server in any language accepts and refuses the
  /// same addresses.
  factory QueueUrl.parse(String raw) =>
      QueueUrl._(configuredAddress(() => readQueueAddress(raw)));
}

/// A broker on Valkey Streams, the case for the VPS.
extension type ValkeyQueueUrl._(ValkeyQueueAddress _address)
    implements ValkeyQueueAddress, QueueUrl {
  /// The broker at [valkey], whose streams start with [prefix].
  ValkeyQueueUrl(ValkeyUrl valkey, {String prefix = ''})
    : this._(ValkeyQueueAddress(valkey, prefix: prefix));

  /// The address of Valkey.
  @redeclare
  ValkeyUrl get valkey => _address.valkey as ValkeyUrl;
}

/// A broker on Google Cloud Pub/Sub, on an emulator reached in plain HTTP
/// without a token when [PubSubAddress.emulator] is set.
extension type PubSubQueueUrl._(PubSubAddress _address)
    implements PubSubAddress, QueueUrl {}

/// A broker on Amazon SQS, called at [SqsAddress.endpoint].
extension type SqsQueueUrl._(SqsAddress _address)
    implements SqsAddress, QueueUrl {}
