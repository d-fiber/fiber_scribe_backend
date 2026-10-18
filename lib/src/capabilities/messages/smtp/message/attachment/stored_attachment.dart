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

part of '../mail_attachment.dart';

/// A file of the storage a template names, before `SmtpClient.send` finds it in
/// the index.
final class _StoredAttachment extends MailAttachment {
  /// The file of [bucket] at the key [arguments] give, named [filename]
  /// in the email.
  _StoredAttachment(this.bucket, this.arguments, {required String filename})
    : super._(filename);

  /// The declaration of the storage the file lives at.
  final BucketClient bucket;

  /// The arguments that fill the key of [bucket].
  final List<String> arguments;

  /// This file as the queue carries it, with the key, type and size the
  /// index of the storage knows.
  ///
  /// Throws a [StateError] when nothing is uploaded at [bucket] with
  /// [arguments].
  @override
  Future<_IndexedAttachment> _resolve() async {
    final object =
        await bucket.find(arguments) ??
        (throw StateError(
          'Nothing is uploaded at ${bucket.template.source} for $filename.',
        ));
    return _IndexedAttachment(
      filename: filename,
      contentType: object.contentType,
      key: object.key,
      visibility: object.visibility,
      byteSize: object.byteSize,
    );
  }

  @override
  Future<BytesAttachment?> load() => throw StateError(
    '$filename was not found in the index by SmtpClient.send.',
  );

  @override
  Map<String, Object?> toJson() => throw StateError(
    '$filename was not found in the index by SmtpClient.send.',
  );
}

/// A stored file as the queue carries it: where it lives, not its bytes.
final class _IndexedAttachment extends _QueuedAttachment {
  /// The object at [key], seen with [visibility], named [filename], of
  /// [contentType] and [byteSize] bytes.
  _IndexedAttachment({
    required String filename,
    required this.contentType,
    required this.key,
    required this.visibility,
    required this.byteSize,
  }) : super._(filename);

  /// The media type of the file, as the index of the storage knew it.
  final String contentType;

  /// The key of the object in its bucket.
  final ObjectKey key;

  /// Whether the object is public or private, which says where to read it.
  final Visibility visibility;

  /// The size of the file, in bytes, before any encoding, as the index of
  /// the storage knew it.
  final int byteSize;

  @override
  int get _inQueue => 0;

  @override
  int get _byteSize => byteSize;

  @override
  Future<BytesAttachment?> load() async {
    final bytes = await BucketCapability.store.get(key, visibility);
    return bytes == null
        ? null
        : BytesAttachment(bytes, filename: filename, contentType: contentType);
  }

  @override
  Map<String, Object?> toJson() => {
    'filename': filename,
    'content_type': contentType,
    'key': key,
    'visibility': visibility.name,
    'byte_size': byteSize,
  };
}
