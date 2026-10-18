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
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/smtp/drivers/session/smtp_session.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mail_url.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';
import 'package:scribe/src/types/values/clock.dart';

/// A [Mailer] on an SMTP server, which every provider offers.
///
/// Opening a session costs the greeting, `EHLO`, the TLS handshake of
/// `STARTTLS`, a second `EHLO` and `AUTH`, several round trips before the
/// first byte of the email, and more than the email itself. A session that
/// delivered an email is therefore kept for the next one, up to
/// [maxIdleSessions] of them, for [maxIdle] and [maxPerSession] emails at
/// most: a burst of emails, a notification to a thousand accounts, goes
/// through a few connections, and a quiet server holds none for long, since
/// servers close an idle connection on their own. A kept session the server
/// closed meanwhile fails before the message is sent, and the email goes
/// through a new session at once, so that a stale connection never costs a
/// retry of the queue.
///
/// Over `smtp://`, the server must offer `STARTTLS`, and nothing is sent in
/// the clear when it does not: the try fails as a [MailUnavailable]. The
/// reply codes decide the exception. A 5xx on the message, and a 5xx of the
/// class `5.1` on a recipient, an address that does not exist, are a
/// [MailRefused], the second naming the recipients refused. Any other 5xx
/// on a recipient, such as a relay denied, and a 5xx before them, on the
/// greeting, the password or the sender, say the server or its settings
/// are wrong, not the email, so they are a [MailUnavailable], like a 4xx, a
/// timeout or a broken connection: the email is tried again and ends in the
/// dead-letter queue instead of being dropped while the settings are fixed.
///
/// `SmtpCapability.open` builds one for an `smtp://` or `smtps://` address, and
/// `SmtpCapability.close` closes the sessions it keeps.
///
/// ```dart
/// final mailer = SmtpMailer(MailUrl.parse('smtp://user:secret@smtp.example.com'));
/// await mailer.send(email.sentBy(sender));
/// await mailer.close();
/// ```
final class SmtpMailer implements Mailer {
  /// A mailer on the server [_url] names, each exchange bounded by
  /// [timeout] and each email by [limit].
  ///
  /// [onBadCertificate] accepts a certificate the system does not trust; it
  /// exists for tests against a server with a self-signed certificate.
  SmtpMailer(
    this._url, {
    this.timeout = const Duration(seconds: 30),
    this.limit = const Duration(seconds: 50),
    @visibleForTesting this.onBadCertificate,
  });

  /// The most sessions kept between two emails, four, the concurrency of
  /// the mail queue on one instance.
  static const int maxIdleSessions = 4;

  /// How long a session is kept without an email, ten seconds, under the
  /// idle limit of the servers, which RFC 5321 puts at five minutes and
  /// providers often shorten.
  static const Duration maxIdle = Duration(seconds: 10);

  /// The most emails one session delivers, a hundred, under the limits of
  /// the providers that count messages per connection.
  static const int maxPerSession = 100;

  /// The longest one exchange with the server may take.
  final Duration timeout;

  /// The longest one email may take, from the connection to the answer to
  /// its message, 50 seconds by default.
  ///
  /// An exchange of thirty seconds at most may follow another, and the
  /// email would go on long after the queue stopped waiting for it, sent a
  /// second time by the retry while the first send is still under way. The
  /// queue `mail` gives an email two minutes; fifty seconds leave room for
  /// the files read before, and for the second send the delivery makes to
  /// the recipients left after a refusal of the others.
  final Duration limit;

  /// Accepts an untrusted certificate, for tests only.
  final bool Function(X509Certificate certificate)? onBadCertificate;

  /// The server, its port, its security and its credentials.
  final MailUrl _url;

  /// The sessions kept for the next emails, the most recent last.
  final List<SmtpSession> _idle = [];

  /// The timer that closes the kept sessions once they have been idle for
  /// [maxIdle], or null while none is kept.
  Timer? _sweep;

  /// Sends [email] on a kept session, or on a new one.
  ///
  /// A kept session that fails before the message was sent, closed by the
  /// server while it waited, is dropped and the email goes through a new
  /// session; a failure after that point goes on to the caller, since the
  /// server may have taken the email. Both sessions share the [limit] of
  /// the email.
  @override
  Future<void> send(Email email) async {
    final deadline = DateTime.now().add(limit);
    if (_take() case final kept?) {
      try {
        await kept.deliver(email, deadline);
        _keep(kept);
        return;
      } on MailUnavailable {
        await kept.close();
        if (kept.sentMessage) rethrow;
      } on Object {
        await kept.close();
        rethrow;
      }
    }
    final session = await SmtpSession.open(
      _url,
      timeout,
      onBadCertificate,
      deadline,
    );
    try {
      await session.deliver(email, deadline);
    } on Object {
      await session.close();
      rethrow;
    }
    _keep(session);
  }

  /// Closes the sessions kept; the next [send] opens a new one.
  @override
  Future<void> close() async {
    _sweep?.cancel();
    _sweep = null;
    final idle = [..._idle];
    _idle.clear();
    await Future.wait([for (final session in idle) session.close()]);
  }

  /// The most recent kept session still usable, or null, after closing
  /// those that waited longer than [maxIdle] or that the server closed.
  SmtpSession? _take() {
    while (_idle.isNotEmpty) {
      final session = _idle.removeLast();
      if (_isFresh(session)) return session;
      unawaited(session.close());
    }
    return null;
  }

  /// Keeps [session] for the next email, or closes it once it delivered
  /// [maxPerSession] emails or [maxIdleSessions] are already kept.
  void _keep(SmtpSession session) {
    if (session.delivered >= maxPerSession || _idle.length >= maxIdleSessions) {
      unawaited(session.close());
      return;
    }
    _idle.add(session);
    _sweep ??= Timer(maxIdle, _closeStale);
  }

  /// Closes the kept sessions idle for [maxIdle], and waits again while
  /// some are left.
  void _closeStale() {
    _sweep = null;
    final stale = [
      for (final session in _idle)
        if (!_isFresh(session)) session,
    ];
    for (final session in stale) {
      _idle.remove(session);
      unawaited(session.close());
    }
    if (_idle.isNotEmpty) _sweep = Timer(maxIdle, _closeStale);
  }

  /// Whether [session] is still open and was used less than [maxIdle] ago.
  static bool _isFresh(SmtpSession session) =>
      !session.isClosed && Clock.now().difference(session.lastUsed) < maxIdle;
}
