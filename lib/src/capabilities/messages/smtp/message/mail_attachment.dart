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
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_client.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';

part 'attachment/bytes_attachment.dart';
part 'attachment/stored_attachment.dart';

/// A file an email carries: its bytes, or a file of the storage read when
/// the email leaves.
///
/// A small file built for the email, a receipt rendered on the fly, travels
/// with it: [MailAttachment.new] puts its bytes in the queue message, base64
/// encoded, so the bytes of an email are capped at [maxBytesInQueue]
/// together, a queue message being small, 256 KiB on SQS. A file already
/// stored, an invoice uploaded earlier, is named instead:
/// [MailAttachment.stored] puts only its reference in the queue, and the
/// instance that sends the email reads the bytes, so it may weigh up to
/// [maxTotalBytes] with the others. A stored file gone by then holds the
/// email back, logged.
///
/// A template attaches either from its data, and `SmtpClient.send` checks both
/// totals and finds the stored files in the index of the storage.
///
/// ```dart
/// @smtp
/// SmtpClient<Order> receipt(SmtpClientBuilder<Order> m) => m
///   ..subject((order) => 'Your receipt')
///   ..text((order) => 'Your receipt is attached.')
///   ..attach((order) => MailAttachment(
///         receiptPdf(order),
///         filename: 'receipt-${order.number}.pdf',
///         contentType: 'application/pdf',
///       ))
///   ..attach((order) => MailAttachment.stored(
///         Bucket.invoices,
///         [order.accountId, order.id],
///         filename: 'invoice-${order.number}.pdf',
///       ));
/// ```
@immutable
sealed class MailAttachment {
  /// The file made of [bytes], named [filename] in the email, of
  /// [contentType], carried in the queue message.
  ///
  /// Throws an [ArgumentError] for a file name a client would read as a
  /// path or a header, and for a media type that is not `type/subtype`.
  factory MailAttachment(
    Uint8List bytes, {
    required String filename,
    required String contentType,
  }) = BytesAttachment;

  /// An attachment named [filename], for the constructors of the cases.
  ///
  /// Throws an [ArgumentError] for a file name that is empty, longer than
  /// 255 characters, or holds a line break, a slash or a control character.
  MailAttachment._(this.filename) {
    if (filename.isEmpty ||
        filename.length > 255 ||
        _unsafe.hasMatch(filename)) {
      throw ArgumentError.value(
        filename,
        'filename',
        'must be 1 to 255 characters, without a slash or a control character',
      );
    }
  }

  /// The file of the storage at [bucket] with [arguments], named [filename]
  /// in the email, read when the email leaves.
  ///
  /// Throws an [ArgumentError] for a file name a client would read as a
  /// path or a header.
  factory MailAttachment.stored(
    BucketClient bucket,
    List<String> arguments, {
    required String filename,
  }) = _StoredAttachment;

  /// The attachment written in [json] by [toJson]: its bytes, or the
  /// reference of a stored file.
  factory MailAttachment.fromJson(Map<String, Object?> json) =>
      switch (json['data']) {
        final String data => BytesAttachment(
          base64Decode(data),
          filename: json['filename']! as String,
          contentType: json['content_type']! as String,
        ),
        _ => _IndexedAttachment(
          filename: json['filename']! as String,
          contentType: json['content_type']! as String,
          key: ObjectKey(json['key']! as String),
          visibility: Visibility.values.byName(json['visibility']! as String),
          byteSize: json['byte_size']! as int,
        ),
      };

  /// A character a file name must not hold: a control character, a slash
  /// or a backslash, which a client would read as a path.
  static final RegExp _unsafe = RegExp(r'[\x00-\x1f\x7f/\\]');

  /// The most bytes the attachments carried in the queue may weigh
  /// together, before base64: 120 KiB.
  ///
  /// They are encoded twice on the way, once in base64 inside the email and
  /// once more when the sealed email is written in base64url, so they grow
  /// to about 213 KiB, which leaves some 30 KiB for the words of the email
  /// under the 256 KiB of an SQS message.
  static const int maxBytesInQueue = 120 * 1024;

  /// The most bytes the attachments of one email may weigh together, stored
  /// files included, before base64: 10 MiB, well under the 25 MB Gmail
  /// takes and the 40 MB of SES, both counted after an encoding that adds a
  /// third.
  static const int maxTotalBytes = 10 * 1024 * 1024;

  /// The name of the file in the email, as the recipient sees it.
  final String filename;

  /// [attachments] as the queue carries them: each stored file found in the
  /// index of the storage, the others as they are.
  ///
  /// Throws a [StateError] for a stored file nothing is uploaded at, and an
  /// [ArgumentError] when the files weigh more than [maxTotalBytes]
  /// together, or those carried in the queue more than [maxBytesInQueue].
  @internal
  static Future<List<MailAttachment>> resolveAll(
    List<MailAttachment> attachments,
  ) async {
    final resolved = [
      for (final attachment in attachments) await attachment._resolve(),
    ];
    _checkWeight(resolved);
    return resolved;
  }

  /// Throws an [ArgumentError] when [attachments] weigh more than
  /// [maxTotalBytes] together, or those carried in the queue more than
  /// [maxBytesInQueue].
  ///
  /// The queue limit is checked first, so attachments over both limits are
  /// refused for the bytes they carry in the queue.
  static void _checkWeight(List<_QueuedAttachment> attachments) {
    final inQueue = attachments.fold(0, (sum, file) => sum + file._inQueue);
    if (inQueue > maxBytesInQueue) {
      throw ArgumentError.value(
        inQueue,
        'attachments',
        'carry more than $maxBytesInQueue bytes in the queue together',
      );
    }
    final total = attachments.fold(0, (sum, file) => sum + file._byteSize);
    if (total > maxTotalBytes) {
      throw ArgumentError.value(
        total,
        'attachments',
        'weigh more than $maxTotalBytes bytes together',
      );
    }
  }

  /// This attachment as the queue carries it: a stored file found in the
  /// index of the storage, any other as it is.
  ///
  /// Throws a [StateError] for a stored file nothing is uploaded at.
  Future<_QueuedAttachment> _resolve();

  /// This attachment with its bytes, read from the storage for a stored
  /// file, or null when that file is gone.
  ///
  /// Throws what the storage throws when it cannot answer, for the queue to
  /// try again, and a [StateError] for a stored file `SmtpClient.send` did not
  /// find in the index.
  @internal
  Future<BytesAttachment?> load();

  /// This attachment as the queue carries it.
  ///
  /// Throws a [StateError] for a stored file `SmtpClient.send` did not find in
  /// the index, which only `SmtpClient.send` turns into a reference.
  Map<String, Object?> toJson();
}

/// An attachment the queue can carry, its bytes or the reference of a
/// stored file: every attachment once `SmtpClient.send` has resolved it.
///
/// It gives the weight of the file to [MailAttachment.resolveAll], which
/// checks the two limits of an email without asking which kind it holds.
sealed class _QueuedAttachment extends MailAttachment {
  /// An attachment named [filename].
  _QueuedAttachment._(super.filename) : super._();

  /// The bytes this attachment adds to the queue message, before base64.
  int get _inQueue;

  /// The size of the file, in bytes, before any encoding.
  int get _byteSize;

  @override
  Future<_QueuedAttachment> _resolve() async => this;
}
