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

/// A socket that refuses a WebSocket message over a size before dart:io
/// gathers it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The socket of an upgraded WebSocket, which reads the header of each
/// frame as the bytes arrive and closes the connection once a message
/// grows past the bound its constructor takes.
///
/// The `WebSocket` of dart:io gathers a whole message in memory before it
/// hands it over, and has no maximum: a client that declares one frame of
/// half a gigabyte and sends it makes the server hold half a gigabyte,
/// whatever size the route then refuses. This socket sits under dart:io
/// and counts the length each data frame declares, across the
/// continuation frames of one message, control frames left out; once the
/// total passes the bound, it stops reading the socket and calls
/// [onTooLarge], which closes the WebSocket with code 1009, "message too
/// big", so the server holds at most one chunk of the message. Reading
/// stops rather than discarding what follows, so the TCP buffers fill and
/// the client is held back by the network, instead of sending the rest of
/// its message for nothing until the connection is destroyed. The close
/// goes through the WebSocket rather than a frame written here, since
/// dart:io holds the output of the socket for the whole connection. The bytes pass
/// through unchanged otherwise, and every other member goes to the socket
/// it wraps.
///
/// The same reading of frame headers counts what goes the other way:
/// [sentBytes] is the payload of the data frames the connection took from
/// dart:io, so a sender that knows what it handed over knows how much
/// still waits in the memory of the server for a client that reads slowly
/// (`Subscription.maxBufferedBytes`). Pings and pongs are left out, since
/// a client makes the server answer its pings and could otherwise make
/// that count grow without reading anything.
///
/// The length a frame declares is its real size only without compression,
/// so the upgrade that builds this socket negotiates none.
final class CappedSocket extends Stream<Uint8List> implements Socket {
  /// The socket [_socket], whose messages are refused past
  /// [maxMessageBytes] by calling [onTooLarge].
  CappedSocket(this._socket, int maxMessageBytes, {required this.onTooLarge})
    : _meter = _FrameMeter(maxMessageBytes);

  /// What closes the connection once a message passed the bound.
  final void Function() onTooLarge;

  /// The upgraded connection.
  final Socket _socket;

  /// What reads the frame headers of the bytes the client sends.
  final _FrameMeter _meter;

  /// What reads the frame headers of the bytes the server sends.
  final _sent = _FrameHeaders();

  /// The payload bytes of the data frames the connection took so far, the
  /// text or the binary data of each message, headers left out.
  ///
  /// It grows when dart:io hands a frame to the socket, which stops taking
  /// them once the buffers of the system toward the client are full.
  int get sentBytes => _sent.dataBytes;

  /// Whether the connection was closed for a message too large.
  var _refused = false;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    late final StreamSubscription<Uint8List> upstream;
    final controller = StreamController<Uint8List>(
      sync: true,
      onPause: () => upstream.pause(),
      onResume: () {
        if (!_refused) upstream.resume();
      },
      onCancel: () => upstream.cancel(),
    );
    upstream = _socket.listen(
      (chunk) {
        if (_admits(chunk)) {
          controller.add(chunk);
        } else {
          upstream.pause();
        }
      },
      onError: controller.addError,
      onDone: controller.close,
    );
    return controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  /// Whether [chunk] may go to dart:io: false once a message passed the
  /// bound, which stops the reading and closes the connection.
  bool _admits(Uint8List chunk) {
    if (_refused) return false;
    if (_meter.admits(chunk)) return true;
    _refuse();
    return false;
  }

  /// Stops handing bytes to dart:io and lets [onTooLarge] close the
  /// connection.
  void _refuse() {
    _refused = true;
    onTooLarge();
  }

  @override
  Encoding get encoding => _socket.encoding;

  @override
  set encoding(Encoding value) => _socket.encoding = value;

  @override
  void add(List<int> data) => _socket.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);

  /// Sends what [stream] gives, the frames dart:io writes, counting the
  /// payload of their data frames into [sentBytes] as the socket takes
  /// them.
  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      _socket.addStream(stream.map(_counted));

  /// [bytes], once their frame headers are read into [sentBytes].
  List<int> _counted(List<int> bytes) {
    _sent.read(bytes);
    return bytes;
  }

  @override
  Future<void> close() => _socket.close();

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> flush() => _socket.flush();

  @override
  void write(Object? object) => _socket.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _socket.writeln(object);

  @override
  int get port => _socket.port;

  @override
  int get remotePort => _socket.remotePort;

  @override
  InternetAddress get address => _socket.address;

  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);

  @override
  void destroy() => _socket.destroy();
}

/// The count of the bytes a client declares for its WebSocket messages,
/// read from the header of each frame as the bytes arrive.
///
/// The header of a frame says the length of its payload before the payload
/// comes, so the size of a message is known from its headers alone,
/// without holding a byte of it. The data frames of one message, a first
/// frame and its continuations, add up until the frame marked last;
/// control frames, such as a ping, count for nothing.
///
/// ```dart
/// final meter = _FrameMeter(4);
/// meter.admits(Uint8List.fromList([0x81, 0x83, 1, 2, 3, 4, 9, 9, 9])); // true
/// meter.admits(Uint8List.fromList([0x81, 0x85])); // false, 5 bytes
/// ```
final class _FrameMeter {
  /// A meter that admits messages of at most [_maxMessageBytes].
  _FrameMeter(this._maxMessageBytes);

  /// The largest message the client may send, in bytes.
  final int _maxMessageBytes;

  /// The headers of the frames of the client.
  final _headers = _FrameHeaders();

  /// The bytes the data frames of the current message declared so far.
  var _messageBytes = 0;

  /// Whether [chunk] keeps every message within [_maxMessageBytes]: false
  /// as soon as a frame header in it takes a message past the bound.
  bool admits(Uint8List chunk) => _headers.read(chunk, onData: _admitsFrame);

  /// Whether a data frame of [length] bytes, the [last] of its message,
  /// keeps the message within [_maxMessageBytes]; a length past the range
  /// of an int is negative, and refused.
  bool _admitsFrame(int length, {required bool last}) {
    _messageBytes += length;
    if (_messageBytes > _maxMessageBytes || length < 0) return false;
    if (last) _messageBytes = 0;
    return true;
  }
}

/// The reading of the frame headers of one direction of a WebSocket, as
/// the bytes go by: each header is read whole, and the payload that
/// follows it is skipped without being held.
///
/// A header may be cut across two chunks, so the bytes read of it are kept
/// until it is whole. [dataBytes] adds up the payload lengths of the data
/// frames, text, binary and continuation; control frames, a ping, a pong
/// or a close, are read and left out.
///
/// ```dart
/// final headers = _FrameHeaders();
/// headers.read([0x81, 0x02, 0x68, 0x69, 0x89, 0x00]); // true
/// headers.dataBytes; // 2, the text "hi"; the ping counts for nothing
/// ```
final class _FrameHeaders {
  /// The bytes of the header being read, empty between two frames.
  final _header = <int>[];

  /// The bytes of the payload of the current frame still to pass.
  var _payloadLeft = 0;

  /// The payload bytes of every data frame whose header was read.
  int dataBytes = 0;

  /// Reads the frame headers in [chunk], adding the length of each data
  /// frame to [dataBytes] and asking [onData], when given, whether it may
  /// go on: false as soon as it says no.
  bool read(
    List<int> chunk, {
    bool Function(int length, {required bool last})? onData,
  }) {
    var at = 0;
    while (at < chunk.length) {
      if (_payloadLeft > 0) {
        final skipped = _payloadLeft < chunk.length - at
            ? _payloadLeft
            : chunk.length - at;
        _payloadLeft -= skipped;
        at += skipped;
        continue;
      }
      _header.add(chunk[at++]);
      final length = _frameLength();
      if (length == null) continue;
      final opcode = _header[0] & 0x0f;
      final last = _header[0] & 0x80 != 0;
      _header.clear();
      _payloadLeft = length;
      if (opcode >= 0x8) continue;
      dataBytes += length;
      if (onData != null && !onData(length, last: last)) return false;
    }
    return true;
  }

  /// The payload length of the frame whose header [_header] holds, once it
  /// holds the whole header, or null while bytes are missing; a length
  /// past the range of an int is negative.
  int? _frameLength() {
    if (_header.length < 2) return null;
    final short = _header[1] & 0x7f;
    final extended = short == 126 ? 2 : (short == 127 ? 8 : 0);
    final masked = _header[1] & 0x80 != 0;
    if (_header.length < 2 + extended + (masked ? 4 : 0)) return null;
    if (extended == 0) return short;
    var length = 0;
    for (var i = 2; i < 2 + extended; i++) {
      length = (length << 8) | _header[i];
    }
    return length;
  }
}
