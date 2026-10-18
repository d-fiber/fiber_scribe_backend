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

import 'package:scribe/src/capabilities/messages/smtp/drivers/session/smtp_connection.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';

/// What an SMTP server answered to one command: a code and the text of its
/// lines.
///
/// A reply spans one line or more, `250-` on each but the last and `250 `
/// on the last. Its code decides what the mailer reports: the code the
/// command expects lets the conversation go on, a 5xx is a [MailRefused],
/// and any other code a [MailUnavailable], for the queue to try again; on a
/// recipient, its enhanced status code tells an address that does not
/// exist ([refusesAddress]) from a server that refuses to carry the email.
/// Read apart from the dialogue, the bounds of a reply and that mapping
/// live in one place.
///
/// The session reads one after each command and asks it for the code it
/// expects.
///
/// ```dart
/// final reply = await SmtpReply.read(connection, sent: 'EHLO');
/// reply.expect(250); // the lines, or throws
/// ```
final class SmtpReply {
  /// The reply to [sent], of [code], whose lines hold [lines], ended by
  /// [_last] as received.
  const SmtpReply._(this.sent, this.code, this.lines, this._last);

  /// The next reply on [connection], to the command whose verb is [sent],
  /// or to the greeting.
  ///
  /// Throws a [MailUnavailable] for a reply longer than [maxSize] over all
  /// its lines: a server that never stops talking would otherwise fill the
  /// memory until the timeout. The connection throws for one line too long.
  static Future<SmtpReply> read(
    SmtpConnection connection, {
    String sent = 'greeting',
  }) async {
    final lines = <String>[];
    var size = 0;
    while (true) {
      final line = await connection.readLine();
      size += line.length + 2;
      if (size > maxSize) {
        throw MailUnavailable(
          '${connection.host} answered $sent at too great length',
        );
      }
      lines.add(line.length > 4 ? line.substring(4) : '');
      if (line.length < 4 || line[3] != '-') {
        final code =
            int.tryParse(line.length >= 3 ? line.substring(0, 3) : '') ?? 0;
        return SmtpReply._(sent, code, lines, line);
      }
    }
  }

  /// The most bytes one reply may span over all its lines.
  static const int maxSize = 100 * 1024;

  /// The verb of the command this reply answers, `greeting` or `message`
  /// for the two replies no command asks for; never its argument, which may
  /// hold a password or an address.
  final String sent;

  /// The three-digit code of the reply, or 0 when the last line starts with
  /// none.
  final int code;

  /// The text of each line, the code and its separator left out, the first
  /// line first.
  final List<String> lines;

  /// The last line as the server sent it, which an error quotes.
  final String _last;

  /// Whether the server refuses for good, with a 5xx.
  bool get isPermanent => code >= 500 && code < 600;

  /// Whether the server refuses for good the address the command named: a
  /// 5xx whose enhanced status code (RFC 3463) is of the class `5.1`, the
  /// status of an address, such as `550 5.1.1` for a mailbox that does not
  /// exist.
  ///
  /// Any other 5xx on a recipient, such as `554 5.7.1 Relay access
  /// denied`, says the server or its settings are at fault, not the
  /// address, and so does a 5xx without an enhanced code, which cannot tell
  /// the two apart: only this one puts an address on the suppression list.
  bool get refusesAddress => isPermanent && _addressStatus.hasMatch(lines.last);

  /// The exception this reply means for a command that expected another
  /// code: a [MailRefused] for a 5xx, a [MailUnavailable] for any other
  /// code, quoting the last line with every address masked.
  MailException get failure {
    final detail = '$sent answered ${withoutAddresses(_last)}';
    return isPermanent ? MailRefused(detail) : MailUnavailable(detail);
  }

  /// The lines of this reply, when its code is [expected].
  ///
  /// Throws its [failure] for any other code.
  List<String> expect(int expected) {
    if (code == expected) return lines;
    throw failure;
  }

  /// The start of a reply text whose enhanced status code is of the class
  /// `5.1`, from `5.1.0` to `5.1.999`.
  static final RegExp _addressStatus = RegExp(r'^5\.1\.\d{1,3}(?!\d)');
}
