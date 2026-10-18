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

import 'package:path/path.dart' as p;
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:shelf_static/shelf_static.dart';

/// A handler that answers each request with the file at the same path
/// under the directory [path], `public` by default.
///
/// [path] is relative to the working directory of the server. A path with
/// no file answers 404, so a [Cascade] tries the routes next. With
/// [defaultDocument], a request for a directory answers the file of that
/// name inside it, such as `index.html`.
///
/// With [scanOnce], the files under [path] are listed once, here, and a
/// request for any other path answers 404 without touching the disk. The
/// static handler comes first in the server scribe generates, so without the
/// list every request, a route included, costs a look at the disk. It
/// suits a production server, whose `public/` does not change while it
/// runs; the development server leaves it off, so a file added to
/// `public/` is served at once. A file reached through a linked folder is
/// not listed. A path that holds a control character once decoded, such as
/// a NUL, answers 404 in both modes, and so does a path with a segment
/// that starts with a dot, such as `.env`, other than the `.well-known`
/// folder at the root: a file a tool left in `public/` is not published
/// by accident.
///
/// Throws an [ArgumentError] when [path] is not a directory.
///
/// ```dart
/// final handler = createStaticFileHandler(defaultDocument: 'index.html');
/// ```
Handler createStaticFileHandler({
  String path = 'public',
  String? defaultDocument,
  bool scanOnce = false,
}) {
  final files = fromShelfHandler(
    createStaticHandler(path, defaultDocument: defaultDocument),
  );
  if (!scanOnce) {
    return (context) =>
        _namesAFile(context.request.url) ? files(context) : _notFound;
  }
  final served = _servedPaths(path, defaultDocument);
  return (context) => served.contains(_requestedPath(context.request.url))
      ? files(context)
      : _notFound;
}

/// The answer to a path with no file, which a [Cascade] passes on, one
/// instance for every request, since every request for a route gets it.
final _notFound = sharedResponse(HttpStatus.notFound, 'Not Found');

/// The path of [url] as [_servedPaths] lists it: its segments, decoded,
/// joined by `/`.
///
/// A path with no escape and no leading slash already is that, which is
/// every path of a route in practice, so only the others are split and
/// decoded.
///
/// ```dart
/// _requestedPath(Uri.parse('todos/7')); // todos/7
/// _requestedPath(Uri.parse('a%20b.txt')); // a b.txt
/// ```
String _requestedPath(Uri url) {
  final path = url.path;
  if (!path.contains('%') && !path.startsWith('/')) return path;
  return url.pathSegments.join('/');
}

/// Whether [url] can name a file that is served: no segment of its path,
/// once decoded, holds a control character, and none is [_hidden].
///
/// The system reads a file path up to its first NUL, so
/// `/hello.txt%00.html` would open `hello.txt` while shelf_static takes
/// the type of the reply from `.html`, and serve a text file as a page. The
/// list `scanOnce` keeps holds neither kind of path, so only a handler that
/// looks at the disk asks.
///
/// ```dart
/// _namesAFile(Uri.parse('hello.txt')); // true
/// _namesAFile(Uri.parse('hello.txt%00.html')); // false
/// _namesAFile(Uri.parse('%2eenv')); // false
/// ```
bool _namesAFile(Uri url) {
  final segments = url.pathSegments;
  if (_hasHidden(segments)) return false;
  return !segments.any(
    (segment) => segment.codeUnits.any((unit) => unit < 0x20),
  );
}

/// Whether one of [segments], the decoded segments of a path from the
/// served folder down, is [_hidden].
bool _hasHidden(List<String> segments) {
  for (var index = 0; index < segments.length; index++) {
    if (_hidden(segments[index], first: index == 0)) return true;
  }
  return false;
}

/// Whether [segment] names a hidden file or folder, one whose name starts
/// with a dot, which is never served; [first] says whether it is the first
/// segment of the path, the only place where `.well-known` is served.
///
/// A dot file in `public/` is almost always one a tool left there, a
/// `.env`, a version control folder or an editor's `.DS_Store`, and
/// serving it would publish what it holds. `.well-known` at the root is
/// the folder of RFC 8615, where `security.txt` and the files that prove
/// a domain live, so it alone is served.
///
/// ```dart
/// _hidden('.env', first: true); // true
/// _hidden('.well-known', first: true); // false
/// _hidden('.well-known', first: false); // true
/// ```
bool _hidden(String segment, {required bool first}) =>
    segment.startsWith('.') && !(first && segment == '.well-known');

/// Every path under [root] that a request may ask for, as the segments of
/// its URL joined by `/`: each file, and each folder holding
/// [defaultDocument], with and without its trailing slash. A file with a
/// [_hidden] segment in its path is left out, so it answers 404.
Set<String> _servedPaths(String root, String? defaultDocument) {
  final served = <String>{};
  for (final entity in Directory(root).listSync(recursive: true)) {
    if (entity is Directory) continue;
    final relative = p.relative(entity.path, from: root);
    final segments = p.split(relative);
    if (_hasHidden(segments)) continue;
    served.add(segments.join('/'));
    if (defaultDocument != null && segments.last == defaultDocument) {
      final folder = segments.sublist(0, segments.length - 1).join('/');
      served
        ..add(folder)
        ..add(folder.isEmpty ? '' : '$folder/');
    }
  }
  return served;
}
