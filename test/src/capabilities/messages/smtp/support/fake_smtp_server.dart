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

/// An SMTP server on this machine that answers as a test scripts it, and
/// keeps the command lines it received.
///
/// Every command is accepted unless [answer] says otherwise: a reply for
/// the line it is given, or null for the usual one. The message itself,
/// between `DATA` and its closing dot, is kept in [messages] and answered
/// by [answer] with the line `.`. With a [lineDelay], each line waits that
/// long before it is read, as on a server or a machine under load.
final class FakeSmtpServer {
  /// The server listening on [_server], which serves each connection.
  FakeSmtpServer._(this._server, this.answer, this.greeting, this.lineDelay) {
    _server.listen(_serve);
  }

  /// Starts a server on a free port of the loopback interface, answering
  /// with [answer], greeting with [greeting], and reading each line after
  /// [lineDelay].
  static Future<FakeSmtpServer> start({
    String? Function(String line)? answer,
    String greeting = '220 fake ESMTP\r\n',
    Duration lineDelay = Duration.zero,
  }) async => FakeSmtpServer._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    answer ?? (_) => null,
    greeting,
    lineDelay,
  );

  /// The socket the clients connect to.
  final ServerSocket _server;

  /// The scripted reply to a line, or null for the usual one.
  final String? Function(String line) answer;

  /// What the server writes when a client connects.
  final String greeting;

  /// How long each line waits before it is read.
  final Duration lineDelay;

  /// The command lines received, in order, the message bodies left out.
  final List<String> received = [];

  /// The messages received, each as the lines between `DATA` and its dot.
  final List<List<String>> messages = [];

  /// The address of a mailer on this server, in the clear, as a server on
  /// this machine allows.
  String get url => 'smtp://127.0.0.1:${_server.port}?tls=none';

  /// Stops listening.
  Future<void> close() => _server.close();

  /// Greets [socket], then answers each of its lines, keeping the commands
  /// in [received] and each message in [messages], and closes it after
  /// `QUIT`.
  void _serve(Socket socket) {
    List<String>? message;
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    socket.write(greeting);
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .asyncMap((line) async {
          if (lineDelay > Duration.zero) await Future<void>.delayed(lineDelay);
          return line;
        })
        .listen((line) {
          if (message != null) {
            if (line != '.') {
              message!.add(line);
              return;
            }
            messages.add(message!);
            message = null;
          } else {
            received.add(line);
          }
          final reply = answer(line) ?? _usual(line);
          if (line.toUpperCase() == 'DATA' && reply.startsWith('354')) {
            message = [];
          }
          socket.write(reply);
          if (line.toUpperCase() == 'QUIT') unawaited(socket.close());
        }, onError: (Object _) {});
  }

  /// The reply a willing server gives to [line]: its extensions to
  /// `EHLO`, `354` to `DATA`, `221` to `QUIT`, and `250` to anything else.
  static String _usual(String line) => switch (line.toUpperCase()) {
    final verb when verb.startsWith('EHLO') => '250-fake\r\n250 8BITMIME\r\n',
    'DATA' => '354 go ahead\r\n',
    'QUIT' => '221 bye\r\n',
    _ => '250 ok\r\n',
  };
}
