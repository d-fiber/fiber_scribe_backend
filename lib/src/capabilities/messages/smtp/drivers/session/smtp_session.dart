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
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/drivers/session/smtp_connection.dart';
import 'package:scribe/src/capabilities/messages/smtp/drivers/session/smtp_reply.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mail_url.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mime_message.dart';
import 'package:scribe/src/types/values/clock.dart';

/// One conversation with an SMTP server, from the greeting to `QUIT`: the
/// commands, in their order, and what each reply means for the email.
///
/// Sending an email is a fixed dialogue, and where a refusal falls in it
/// decides whether the email or the settings are at fault. The session holds
/// that dialogue alone: an [SmtpConnection] carries the bytes and turns to
/// TLS, and an [SmtpReply] reads and bounds each answer.
///
/// [open] connects and introduces itself (`EHLO`, `STARTTLS`, `AUTH
/// PLAIN`), [deliver] runs the exchange for one email (`MAIL FROM`, `RCPT
/// TO`, `DATA`) and may run again on the same session for the next email,
/// and [close] says goodbye. A reply is bounded in length, an exchange in
/// time, and an error names only the verb of the command it answers, never
/// its argument.
///
/// `SmtpMailer` opens one when it has no idle session, and keeps it for
/// the next email.
///
/// ```dart
/// final deadline = DateTime.now().add(const Duration(seconds: 50));
/// final session = await SmtpSession.open(url, timeout, null, deadline);
/// try {
///   await session.deliver(email, deadline);
/// } finally {
///   await session.close();
/// }
/// ```
final class SmtpSession {
  /// A session with the server at [_url], over [_connection].
  SmtpSession._(this._url, this._connection);

  /// A session with the server at [url], connected, in TLS, and
  /// authenticated when [url] holds credentials, ready for [deliver].
  ///
  /// A 5xx on the greeting, `EHLO` or `AUTH`, and a server without
  /// `STARTTLS`, throw a [MailUnavailable], since the server or its
  /// settings are at fault, as does a server that cannot be reached. The
  /// connection is closed before the error goes on. Every wait ends by
  /// [deadline] too, when given, as one past the timeout does.
  static Future<SmtpSession> open(
    MailUrl url,
    Duration timeout,
    bool Function(X509Certificate)? onBadCertificate,
    DateTime? deadline,
  ) async {
    final session = SmtpSession._(
      url,
      await SmtpConnection.open(url, timeout, onBadCertificate, deadline),
    );
    try {
      await session._introduce();
    } on Object catch (error) {
      await session._connection.close();
      if (error is MailRefused) throw MailUnavailable(error.message);
      rethrow;
    }
    return session;
  }

  /// The server, its port, its security and its credentials.
  final MailUrl _url;

  /// The socket the commands and replies go through.
  final SmtpConnection _connection;

  /// How many emails this session delivered.
  int get delivered => _delivered;

  /// The count [delivered] answers.
  int _delivered = 0;

  /// When this session last finished an exchange, which tells a pool how
  /// long it has been idle.
  DateTime get lastUsed => _lastUsed;

  /// The moment [lastUsed] answers, set when the session opens and after
  /// each email it delivers.
  DateTime _lastUsed = Clock.now();

  /// Whether the last [deliver] started to send the message itself, after
  /// which the server may have taken it even when the call failed.
  ///
  /// A mailer tries an email again on a new session only while this is
  /// false: before the message, nothing was delivered.
  bool get sentMessage => _sentMessage;

  /// The flag [sentMessage] answers.
  bool _sentMessage = false;

  /// Whether the server or the network closed the connection.
  bool get isClosed => _connection.isClosed;

  /// Sends [email] with its attachments, from `MAIL FROM` to the final dot,
  /// done by [deadline].
  ///
  /// Each wait has the timeout, and none goes past [deadline]: one past it
  /// throws a [MailUnavailable], as a timeout does, so that the whole
  /// exchange ends before the queue stops waiting for it and sends the
  /// email again.
  ///
  /// A 5xx on `MAIL FROM` throws a [MailUnavailable], since the sender is
  /// a setting. Recipients that do not exist make a [MailRefused] naming
  /// them, any other refusal of a recipient a [MailUnavailable], and a 5xx
  /// on the message a [MailRefused] naming none.
  Future<void> deliver(Email email, DateTime deadline) async {
    _sentMessage = false;
    _connection.deadline = deadline;
    try {
      try {
        await _command('MAIL FROM:<${email.from!.email}>', 250);
      } on MailRefused catch (refusal) {
        throw MailUnavailable(refusal.message);
      }
      await _transmit(email);
    } finally {
      _connection.deadline = null;
    }
    _delivered++;
    _lastUsed = Clock.now();
  }

  /// Opens the exchange up to the sender: greeting, `EHLO`, `STARTTLS` and
  /// the password.
  Future<void> _introduce() async {
    (await SmtpReply.read(_connection)).expect(220);
    var features = await _hello();
    if (_url.security.upgradesWithStartTls) {
      if (!features.contains('STARTTLS')) {
        throw const MailRefused(
          'the server does not offer STARTTLS, and nothing is sent in the clear',
        );
      }
      await _command('STARTTLS', 220);
      await _connection.secure();
      features = await _hello();
    }
    if (_url.credentials case (:final user, :final password)?) {
      final token = base64.encode(
        utf8.encode('\u0000$user\u0000${password ?? ''}'),
      );
      await _command('AUTH PLAIN $token', 235);
    }
  }

  /// Names the recipients and sends the message, whose refusal is final.
  ///
  /// The message goes line by line, each line that starts with a dot with
  /// that dot doubled, though `mimeLines` starts none with one, then the
  /// final dot.
  ///
  /// Every recipient is named, even after one is refused, so that one
  /// address that does not exist does not hide the others. The message is
  /// sent only when the server took them all: those it refused as
  /// addresses that do not exist ([SmtpReply.refusesAddress]) make a
  /// [MailRefused] naming them, for the delivery to suppress them and send
  /// again to the others, and any other refusal of a recipient, a 4xx or a
  /// 5xx such as a relay denied, a [MailUnavailable], since the server or
  /// its settings are at fault and nothing was sent.
  Future<void> _transmit(Email email) async {
    final unknown = <MailAddress>[];
    MailException? unknownFailure;
    MailException? failure;
    for (final recipient in email.recipients) {
      final reply = await _ask('RCPT TO:<${recipient.email}>');
      if (reply.code == 250 || reply.code == 251) continue;
      if (reply.refusesAddress) {
        unknown.add(recipient);
        unknownFailure ??= reply.failure;
      } else {
        failure ??= reply.failure;
      }
    }
    if (unknownFailure != null) {
      throw MailRefused(unknownFailure.message, recipients: unknown);
    }
    if (failure != null) throw MailUnavailable(failure.message);
    await _command('DATA', 354);
    _sentMessage = true;
    await _connection.writeLines(
      mimeLines(email)
          .map((line) => line.startsWith('.') ? '.$line' : line)
          .followedBy(const ['.']),
    );
    (await SmtpReply.read(_connection, sent: 'message')).expect(250);
  }

  /// Says goodbye, waits for the server to answer it, and closes the
  /// connection.
  ///
  /// RFC 5321 asks a client to wait for the reply to `QUIT` before it
  /// closes: closed at once, the connection may be gone before a slow or
  /// busy server reads the `QUIT`, and the server sees a dropped session.
  /// The farewell has two seconds in all. Every email of this session is
  /// already accepted when this runs, so a farewell that fails or that the
  /// server does not answer changes nothing and is not reported.
  Future<void> close() async {
    if (!_connection.isClosed) {
      await _farewell()
          .timeout(const Duration(seconds: 2))
          .then<void>((_) {}, onError: (Object _) {});
    }
    await _connection.close();
  }

  /// Sends `QUIT` and reads the reply, whatever its code.
  Future<void> _farewell() async {
    await _connection.write('QUIT\r\n');
    await SmtpReply.read(_connection, sent: 'QUIT');
  }

  /// Says `EHLO` with [helloName], and answers the extensions the server
  /// offers, such as `STARTTLS`.
  Future<Set<String>> _hello() async {
    final name = helloName(Platform.localHostname, _connection.localAddress);
    final lines = await _command('EHLO $name', 250);
    return {
      for (final line in lines.skip(1)) line.split(' ').first.toUpperCase(),
    };
  }

  /// Sends [line] and answers the lines of the reply once its code is
  /// [expected].
  ///
  /// Throws what [SmtpReply.expect] throws for another code, naming the
  /// verb only, never the arguments, which may hold a password or an
  /// address.
  Future<List<String>> _command(String line, int expected) async =>
      (await _ask(line)).expect(expected);

  /// Sends [line] and answers the reply, whatever its code, which names
  /// the verb of [line] only.
  Future<SmtpReply> _ask(String line) async {
    await _connection.write('$line\r\n');
    return SmtpReply.read(_connection, sent: line.split(' ').first);
  }

  /// The name this host gives in `EHLO`: [hostname] when it is a full
  /// domain name, and otherwise the address literal of [local], the address
  /// this end of the connection has.
  ///
  /// RFC 5321 asks for one or the other, and the name of a container, such
  /// as `f86210372cae`, is neither; a server may refuse it.
  @visibleForTesting
  static String helloName(String hostname, InternetAddress local) {
    if (_domain.hasMatch(hostname)) return hostname;
    return local.type == InternetAddressType.IPv6
        ? '[IPv6:${local.address}]'
        : '[${local.address}]';
  }

  /// A fully qualified domain name, labels of letters, digits and dashes.
  static final RegExp _domain = RegExp(
    r'^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$',
  );
}
