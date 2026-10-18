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
import 'dart:developer';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';
import 'package:watcher/watcher.dart';

/// The folders of a project whose changes never call for a reload: tool
/// output and version control.
const _ignoredFolders = {'.dart_tool', 'build', '.git'};

/// How long the reload waits after a change for the changes that follow
/// it, so saving several files reloads once.
const _settleTime = Duration(milliseconds: 500);

/// Starts the server [initializer] returns, and starts it again on new
/// code each time a Dart file of the project changes.
///
/// The development server `scribe dev` generates calls it. The process runs
/// with the VM service on; every `.dart` file under the working directory
/// is watched, `routes/`, `main.dart` and the generated `.scribe/` included,
/// but not `.dart_tool/`, `build/` nor `.git/`. After a change, the VM
/// reloads the sources of every isolate, the server is closed and
/// [initializer] opens a new one on the new code, in the same process.
///
/// Each line it prints starts with `[hotreload]`, which `scribe dev` reads:
/// one when reloading is on, one per reload, and on standard error one per
/// reload the VM refused, after which the old code keeps serving. Without
/// the VM service, the server starts once and a line says reloading is
/// off.
///
/// ```dart
/// void main() {
///   hotReload(() => serve(handler, InternetAddress.anyIPv6, 8080));
/// }
/// ```
void hotReload(FutureOr<HttpServer> Function() initializer) {
  unawaited(_HotReload(initializer).start());
}

/// One hot-reloading server: the server running now, and what reloads it.
final class _HotReload {
  /// The reloading of the server [_initializer] opens.
  _HotReload(this._initializer);

  /// What opens the server, on the code loaded at the time of the call.
  final FutureOr<HttpServer> Function() _initializer;

  /// The server running now.
  HttpServer? _server;

  /// The VM service the sources are reloaded through.
  late final VmService _service;

  /// The pending reload of a burst of changes.
  Timer? _settle;

  /// The reload under way, so changes made during it reload once more.
  Future<void>? _reloading;

  /// Whether a change arrived while [_reloading] ran.
  var _changedWhileReloading = false;

  /// Connects to the VM service, opens the server and watches the project.
  Future<void> start() async {
    final uri = (await Service.getInfo()).serverWebSocketUri;
    if (uri == null) {
      stdout.writeln(
        '[hotreload] Hot reload not enabled. Run this app with '
        '--enable-vm-service (or use debug run) in order to enable hot '
        'reload.',
      );
      _server = await _initializer();
      return;
    }
    _service = await vmServiceConnectUri(uri.toString());
    final watcher = DirectoryWatcher(Directory.current.path);
    watcher.events.where(_callsForReload).listen((_) => _scheduleReload());
    await watcher.ready;
    stdout.writeln('[hotreload] Hot reload is enabled.');
    _server = await _initializer();
  }

  /// Whether [event] changed a Dart file outside the ignored folders.
  bool _callsForReload(WatchEvent event) {
    if (p.extension(event.path) != '.dart') return false;
    final relative = p.relative(event.path, from: Directory.current.path);
    return !p.split(relative).any(_ignoredFolders.contains);
  }

  /// Reloads once the changes have settled, or once more after the reload
  /// under way.
  void _scheduleReload() {
    _settle?.cancel();
    _settle = Timer(_settleTime, () {
      if (_reloading != null) {
        _changedWhileReloading = true;
        return;
      }
      _reloading = _reload().whenComplete(() {
        _reloading = null;
        if (_changedWhileReloading) {
          _changedWhileReloading = false;
          _scheduleReload();
        }
      });
    });
  }

  /// Reloads the sources of every isolate, then reopens the server on the
  /// new code, or reports on standard error why the VM refused.
  Future<void> _reload() async {
    final service = _service;
    final failures = <String>[];
    for (final isolate in (await service.getVM()).isolates ?? <IsolateRef>[]) {
      final id = isolate.id;
      if (id == null) continue;
      final report = await service.reloadSources(id);
      if (report.success != true) failures.add(_reasonOf(report));
    }
    if (failures.isNotEmpty) {
      stderr.writeln(
        '[hotreload] ${_time()} - Hot reload failed: ${failures.join('\n')}',
      );
      return;
    }
    await _server?.close(force: true);
    _server = await _initializer();
    stdout.writeln('[hotreload] ${_time()} - Application reloaded.');
  }

  /// What a refused reload [report] says went wrong.
  static String _reasonOf(ReloadReport report) {
    final notices = report.json?['notices'];
    if (notices is List) {
      final messages = [
        for (final notice in notices)
          if (notice is Map && notice['message'] is String) notice['message'],
      ];
      if (messages.isNotEmpty) return messages.join('\n');
    }
    return '$report';
  }

  /// The time now, as `HH:MM:SS`.
  static String _time() {
    final now = DateTime.now();
    return [
      now.hour,
      now.minute,
      now.second,
    ].map((part) => '$part'.padLeft(2, '0')).join(':');
  }
}
