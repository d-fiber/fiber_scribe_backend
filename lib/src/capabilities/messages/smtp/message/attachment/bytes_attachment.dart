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

/// A file an email carries with its bytes, built by [MailAttachment.new],
/// and every attachment as the mailer receives it.
final class BytesAttachment extends _QueuedAttachment {
  /// The file made of [bytes], named [filename] in the email, of
  /// [contentType].
  ///
  /// Throws an [ArgumentError] for a file name a client would read as a
  /// path or a header, and for a media type that is not `type/subtype`.
  BytesAttachment(
    this.bytes, {
    required String filename,
    required this.contentType,
  }) : super._(filename) {
    if (!_mediaType.hasMatch(contentType)) {
      throw ArgumentError.value(
        contentType,
        'contentType',
        'must be a media type, such as application/pdf',
      );
    }
  }

  /// The shape of a media type, `type/subtype` without parameters, which
  /// goes into a header of the message and so must not break a line.
  static final RegExp _mediaType = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*/[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*$',
  );

  /// The bytes of the file.
  final Uint8List bytes;

  /// The media type of the file, such as `application/pdf`.
  final String contentType;

  @override
  int get _inQueue => bytes.length;

  @override
  int get _byteSize => bytes.length;

  @override
  Future<BytesAttachment> load() async => this;

  @override
  Map<String, Object?> toJson() => {
    'filename': filename,
    'content_type': contentType,
    'data': base64Encode(bytes),
  };
}
