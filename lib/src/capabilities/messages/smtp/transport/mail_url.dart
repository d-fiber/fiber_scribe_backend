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

import 'package:scribe/src/process/config/service_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// How an SMTP connection is protected, read from the scheme of `MAIL_URL`
/// and its `tls` parameter.
///
/// Each case carries what the connection does with it: the port it uses
/// when the address names none, and when TLS starts, so that the session
/// asks the case instead of comparing it.
///
/// ```dart
/// SmtpSecurity.implicitTls.defaultPort; // 465
/// SmtpSecurity.startTls.upgradesWithStartTls; // true
/// ```
enum SmtpSecurity {
  /// TLS from the first byte, on port 465 by default.
  implicitTls(defaultPort: 465, tlsFromStart: true),

  /// Plain at first, then TLS through `STARTTLS`, which must be offered; on
  /// port 587 by default.
  startTls(defaultPort: 587, upgradesWithStartTls: true),

  /// Plain all the way, refused for any host but this machine or a name
  /// without a dot, such as a service of a compose file; on port 587 by
  /// default.
  none(defaultPort: 587);

  /// A security on [defaultPort], in TLS from the first byte when
  /// [tlsFromStart], turned to TLS after the greeting when
  /// [upgradesWithStartTls].
  const SmtpSecurity({
    required this.defaultPort,
    this.tlsFromStart = false,
    this.upgradesWithStartTls = false,
  });

  /// The port of the server when the address names none.
  final int defaultPort;

  /// Whether the connection speaks TLS from its first byte.
  final bool tlsFromStart;

  /// Whether the connection turns to TLS through `STARTTLS` after the
  /// greeting, and gives up when the server does not offer it.
  final bool upgradesWithStartTls;
}

/// The user an SMTP server authenticates the sender as, and the password,
/// null when the address carries none.
typedef SmtpCredentials = ({String user, String? password});

/// The address of the SMTP server, read from `MAIL_URL`: a relay of the
/// project's mail provider, or a local one.
///
/// ```text
/// smtp://user:password@smtp.example.com:587      STARTTLS, required
/// smtps://user:password@smtp.example.com:465     TLS from the first byte
/// smtp://127.0.0.1:1025?tls=none                 plain, for a local server only
/// ```
///
/// SMTP is the one transport: every provider takes it, and Amazon SES on
/// AWS answers at `email-smtp.<region>.amazonaws.com`, so a project moves
/// from one target to another by changing this address. A password holding
/// `/`, `@` or `:` is percent-encoded. `SmtpCapability.open` parses it.
///
/// ```dart
/// final url = MailUrl.parse('smtp://user:password@smtp.example.com');
/// url.port; // 587
/// ```
final class MailUrl {
  /// An SMTP server, read from its URL.
  const MailUrl._({
    required this.host,
    required this.port,
    required this.security,
    this.credentials,
  });

  /// The SMTP server [uri] names, with its security from its scheme and its
  /// `tls` parameter, and its default port from its security.
  ///
  /// Throws a [ConfigurationError] for `tls=none` after `smtps://`, any
  /// other value of `tls`, or a plain connection to another machine.
  factory MailUrl._fromUri(Uri uri) {
    final security = switch ((uri.scheme, uri.queryParameters['tls'])) {
      ('smtps', null) => SmtpSecurity.implicitTls,
      ('smtp', null) => SmtpSecurity.startTls,
      ('smtp', 'none') => SmtpSecurity.none,
      _ => throw ConfigurationError.invalid(
        _variable,
        'tls=none only after smtp://',
      ),
    };
    if (security == SmtpSecurity.none && !_isLocal(uri.host)) {
      throw ConfigurationError.invalid(
        _variable,
        'tls=none only for a server on this machine, so that no password crosses a network in the clear',
      );
    }
    final (:user, :password) = ServiceAddress(uri).credentials;
    return MailUrl._(
      host: uri.host,
      port: uri.hasPort ? uri.port : security.defaultPort,
      security: security,
      credentials: user == null ? null : (user: user, password: password),
    );
  }

  /// The address in [raw].
  ///
  /// Throws a [ConfigurationError] naming `MAIL_URL` when it is not usable.
  /// The message never quotes the address, which holds a password.
  factory MailUrl.parse(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) {
      throw ConfigurationError.invalid(
        _variable,
        'an smtp:// or smtps:// address',
      );
    }
    return switch (uri.scheme) {
      'smtp' || 'smtps' => MailUrl._fromUri(uri),
      _ => throw ConfigurationError.unsupportedScheme(
        _variable,
        'smtp:// or smtps://',
      ),
    };
  }

  /// The variable the address is read from, which errors name.
  static const String _variable = 'MAIL_URL';

  /// Whether [host] is this machine, or a name without a dot, such as the
  /// name of a service in a compose file.
  ///
  /// An address is local only when it is a loopback one, `127.0.0.0/8` or
  /// `::1`: `[2001:4860:4860::8888]` has no dot and is not. A label of
  /// digits, or `0x` and hexadecimal digits, is not a name either: the
  /// resolver reads `134744072` and `0x08080808` as the address `8.8.8.8`.
  ///
  /// ```dart
  /// MailUrl._isLocal('mailpit'); // true
  /// MailUrl._isLocal('134744072'); // false
  /// ```
  static bool _isLocal(String host) {
    if (InternetAddress.tryParse(host) case final address?) {
      return address.isLoopback;
    }
    return host == 'localhost' ||
        !host.contains('.') && !_numericLabel.hasMatch(host);
  }

  /// A label the resolver reads as an address: decimal digits, or `0x` and
  /// hexadecimal digits.
  static final RegExp _numericLabel = RegExp(
    r'^(?:0x[0-9a-f]*|[0-9]+)$',
    caseSensitive: false,
  );

  /// The host name or address of the server.
  final String host;

  /// The port of the server, 465 or 587 unless the address gives one.
  final int port;

  /// How the connection is protected.
  final SmtpSecurity security;

  /// The user and password to authenticate with, or null to send without
  /// authenticating, when the address names no user.
  ///
  /// A password without a user, as in `smtp://:secret@host`, is ignored,
  /// since `AUTH PLAIN` needs a user.
  final SmtpCredentials? credentials;

  /// The user to authenticate as, or null to send without authenticating.
  String? get username => credentials?.user;

  /// The password of [username], or null.
  String? get password => credentials?.password;
}
