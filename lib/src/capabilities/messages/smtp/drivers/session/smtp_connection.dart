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
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:scribe/src/capabilities/messages/smtp/transport/mail_url.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';

/// The socket under an SMTP conversation: it writes text, reads it back line
/// by line, and turns to TLS in the middle, after `STARTTLS`.
///
/// `Socket` cannot be upgraded to TLS once open, and `STARTTLS` needs
/// exactly that; a `RawSocket` can, through `RawSecureSocket.secure`. The
/// connection buffers what arrives and wakes the one reader or writer that
/// waits, so the session above it reads replies without touching bytes.
/// Every wait is bounded by the timeout, and by the deadline of the email
/// under way once the session sets [deadline], and every failure is a
/// [MailUnavailable] naming the host, for the queue to try again.
///
/// `SmtpSession.open` opens one, which the mailer keeps between emails.
///
/// ```dart
/// final connection = await SmtpConnection.open(url, timeout, null, null);
/// await connection.write('EHLO mail.fiber.dev\r\n');
/// await connection.readLine(); // 250-mail.example.com
/// await connection.close();
/// ```
final class SmtpConnection {
  /// A connection to [host], bounded by [_timeout] and [deadline], not
  /// listening yet.
  SmtpConnection._(
    this.host,
    this._timeout,
    this._onBadCertificate,
    this.deadline,
  );

  /// A connection to the server at [url], in TLS from the first byte when
  /// its security says so.
  ///
  /// The TCP connection and the TLS handshake each have the timeout: a
  /// server that accepts the connection and then says nothing does not
  /// hold the email past it. Every wait ends by [deadline] too, when
  /// given, until the session changes it.
  ///
  /// Throws a [MailUnavailable] when the server cannot be reached, or fails
  /// the TLS handshake or does not finish it in time.
  static Future<SmtpConnection> open(
    MailUrl url,
    Duration timeout,
    bool Function(X509Certificate)? onBadCertificate,
    DateTime? deadline,
  ) async {
    final connection = SmtpConnection._(
      url.host,
      timeout,
      onBadCertificate,
      deadline,
    );
    final RawSocket socket;
    try {
      socket = await RawSocket.connect(
        url.host,
        url.port,
        timeout: connection._wait,
      );
    } on SocketException catch (error) {
      throw MailUnavailable(
        '${url.host} could not be reached: ${error.message}',
      );
    }
    connection._attach(
      url.security.tlsFromStart
          ? await connection._handshake(socket, null)
          : socket,
    );
    return connection;
  }

  /// The longest line read, in bytes, CRLF left out.
  static const int maxLine = 1000;

  /// The most bytes received and not yet read, 128 KiB.
  ///
  /// It holds a whole reply of `SmtpReply.maxSize` and the start of the
  /// next. Past it, the server sent what no command asked for, and kept
  /// in memory it would grow until the timeout: the connection stops
  /// reading and fails.
  static const int maxUnread = 128 * 1024;

  /// The host name or address of the server, which errors name.
  final String host;

  /// The longest one read or write may wait.
  final Duration _timeout;

  /// When the email under way must be done, which ends every wait before
  /// it, or null between two emails, for the timeout alone.
  ///
  /// The session sets the deadline of each email before its exchange and
  /// lifts it after, so that a farewell to a kept session has its own
  /// bound.
  DateTime? deadline;

  /// What accepts a certificate the system does not trust, for tests only.
  final bool Function(X509Certificate)? _onBadCertificate;

  /// The socket, replaced by its TLS form after [secure].
  late RawSocket _socket;

  /// The subscription to the events of [_socket].
  late StreamSubscription<RawSocketEvent> _subscription;

  /// The bytes received and not yet read as lines.
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  /// Completed when bytes arrive, for a reader waiting on them.
  Completer<void>? _readable;

  /// Completed when the socket can take more bytes, for a writer waiting on it.
  Completer<void>? _writable;

  /// Whether the server closed the connection, or the socket failed.
  bool _closed = false;

  /// Whether the server sent more than [maxUnread] bytes ahead of what was
  /// read, which closed the connection.
  bool _overflowed = false;

  /// Whether the server closed the connection, or the socket failed.
  bool get isClosed => _closed;

  /// The address this end of the connection has, which `EHLO` may give as
  /// its name.
  InternetAddress get localAddress => _socket.address;

  /// The longest the next wait may take: the timeout, or what is left
  /// before the deadline when that is shorter, never below zero.
  Duration get _wait {
    final end = deadline;
    if (end == null) return _timeout;
    final left = end.difference(DateTime.now());
    if (left <= Duration.zero) return Duration.zero;
    return left < _timeout ? left : _timeout;
  }

  /// Starts listening to [socket], the plain one or its TLS form.
  void _attach(RawSocket socket) {
    _socket = socket;
    _subscription = socket.listen(
      _onEvent,
      onError: (_) => _fail(),
      onDone: _fail,
    );
  }

  /// Reads what [event] brings, and wakes the reader or the writer waiting.
  ///
  /// Bytes past [maxUnread] fail the connection, and those read after it
  /// failed are dropped.
  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        final data = _socket.read();
        if (data != null && !_closed) _buffer.add(data);
        if (_buffer.length > maxUnread) {
          _overflowed = true;
          _buffer.clear();
          _fail();
        }
        _readable?.complete();
        _readable = null;
      case RawSocketEvent.write:
        _writable?.complete();
        _writable = null;
      case RawSocketEvent.readClosed:
      case RawSocketEvent.closed:
        _fail();
    }
  }

  /// Marks the connection closed once the server closed it or the socket
  /// failed, waking the reader and the writer waiting, which then see
  /// [isClosed].
  void _fail() {
    _closed = true;
    _readable?.complete();
    _readable = null;
    _writable?.complete();
    _writable = null;
  }

  /// The next line from the server, without its CRLF, decoded as UTF-8 with
  /// malformed bytes replaced.
  ///
  /// Throws a [MailUnavailable] for a line longer than [maxLine], more than
  /// [maxUnread] bytes sent ahead, a connection the server closed, or a
  /// server that says nothing before the timeout or the deadline. The bound
  /// on a line keeps a server that never ends one from filling the memory
  /// until the timeout.
  Future<String> readLine() async {
    final until = DateTime.now().add(_wait);
    while (true) {
      if (_overflowed) {
        throw MailUnavailable('$host sent more than it was asked for');
      }
      final bytes = _buffer.toBytes();
      for (var index = 0; index + 1 < bytes.length; index++) {
        if (bytes[index] == 13 && bytes[index + 1] == 10) {
          _buffer
            ..clear()
            ..add(Uint8List.sublistView(bytes, index + 2));
          return utf8.decode(
            Uint8List.sublistView(bytes, 0, index),
            allowMalformed: true,
          );
        }
      }
      if (bytes.length > maxLine + 1) {
        throw MailUnavailable('$host sent a line too long to be a reply');
      }
      if (_closed) throw MailUnavailable('$host closed the connection');
      final left = until.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw MailUnavailable('$host did not answer in time');
      }
      final readable = _readable = Completer<void>();
      await readable.future.timeout(left, onTimeout: () {});
    }
  }

  /// Writes [text] to the server in UTF-8, waiting while the socket is full.
  ///
  /// Throws a [MailUnavailable] when the connection is closed, or when the
  /// server stops reading for longer than the timeout, or past the
  /// deadline.
  Future<void> write(String text) => _writeBytes(utf8.encode(text));

  /// Writes each of [lines] to the server, each ended by CRLF, encoded and
  /// sent a chunk of about [_chunk] characters at a time.
  ///
  /// [lines] is read as it is written, so a message of 10 MiB of files is
  /// never held whole, neither as text nor as bytes. Throws what [write]
  /// throws.
  Future<void> writeLines(Iterable<String> lines) async {
    final chunk = StringBuffer();
    for (final line in lines) {
      chunk
        ..write(line)
        ..write('\r\n');
      if (chunk.length >= _chunk) {
        await write('$chunk');
        chunk.clear();
      }
    }
    if (chunk.isNotEmpty) await write('$chunk');
  }

  /// The characters [writeLines] gathers before it writes them, 64 Ki.
  static const int _chunk = 64 * 1024;

  /// Writes [bytes] to the server, waiting while the socket is full, as
  /// [write] says.
  Future<void> _writeBytes(List<int> bytes) async {
    var offset = 0;
    while (offset < bytes.length) {
      if (_closed) throw MailUnavailable('$host closed the connection');
      offset += _socket.write(bytes, offset);
      if (offset < bytes.length) {
        final writable = _writable = Completer<void>();
        _socket.writeEventsEnabled = true;
        await writable.future.timeout(
          _wait,
          onTimeout: () => throw MailUnavailable('$host stopped reading'),
        );
      }
    }
  }

  /// Turns the connection to TLS on the same socket, once the server has
  /// answered `STARTTLS`.
  ///
  /// The server must have sent nothing past its answer: bytes already
  /// received were sent in the clear, and read after the handshake they
  /// would pass for words of the encrypted channel, so that someone on the
  /// path could answer the commands that follow, `EHLO` among them, in the
  /// name of the server.
  ///
  /// Throws a [MailUnavailable] for bytes sent past the answer, or when the
  /// handshake fails or does not finish within the timeout.
  Future<void> secure() async {
    if (_buffer.isNotEmpty) {
      throw MailUnavailable(
        '$host sent bytes in the clear after its answer to STARTTLS',
      );
    }
    _attach(await _handshake(_socket, _subscription));
  }

  /// [socket] in TLS with the server, after a handshake bounded by the
  /// timeout and the deadline; [subscription] is the one listening to
  /// [socket], if any.
  ///
  /// Throws a [MailUnavailable] when the handshake fails or outlasts the
  /// timeout, after closing [socket], which a server that holds a
  /// handshake open would otherwise keep.
  Future<RawSecureSocket> _handshake(
    RawSocket socket,
    StreamSubscription<RawSocketEvent>? subscription,
  ) async {
    try {
      return await RawSecureSocket.secure(
        socket,
        subscription: subscription,
        host: host,
        onBadCertificate: _onBadCertificate,
      ).timeout(_wait);
    } on TlsException catch (error) {
      await socket.close();
      throw MailUnavailable('$host failed TLS: ${error.message}');
    } on SocketException catch (error) {
      await socket.close();
      throw MailUnavailable('$host failed TLS: ${error.message}');
    } on TimeoutException {
      await socket.close();
      throw MailUnavailable('$host did not finish TLS in time');
    }
  }

  /// Stops listening and closes the socket, without a word to the server.
  Future<void> close() async {
    await _subscription.cancel();
    await _socket.close();
  }
}
