import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harpy/demo/demo_gallery.dart';

class DemoMedia {
  DemoMedia._(this.directory, this._server);

  final Directory directory;
  final HttpServer _server;
  final _bundledFiles = <String, Future<File>>{};
  static final _bundledNames = {
    ...demoPhotoSizes.keys,
    ...demoClipSeconds.keys,
    ...demoClipSeconds.keys.map(demoPoster),
  };

  String get origin => 'http://127.0.0.1:${_server.port}';

  static Future<DemoMedia> start(Directory directory) async {
    await directory.create(recursive: true);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final media = DemoMedia._(directory, server);
    server.listen(media._serve);
    return media;
  }

  Future<void> close() async => _server.close(force: true);

  Future<File> _extract(String name) async {
    final bytes = await rootBundle.load('assets/demo/$name');
    return File('${directory.path}/$name').writeAsBytes(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final name = request.uri.pathSegments.length == 1
          ? request.uri.pathSegments.single
          : '';
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
      } else if (name == 'field-notes') {
        response.headers.contentType = ContentType.html;
        response.write(
            '<!doctype html><meta charset="utf-8"><title>Field notes</title>'
            '<meta property="og:title" content="Field notes"><meta property="og:image" content="$origin/$demoBanner">'
            '<h1>Field notes</h1><p>A journal of the afternoon walk.</p><img src="/$demoBanner" width="320">');
      } else if (_bundledNames.contains(name)) {
        final file =
            await _bundledFiles.putIfAbsent(name, () => _extract(name));
        await _sendFile(request, file, name.split('.').last);
      } else if (RegExp(r'^upload-\d+\.(png|jpg|gif|mp4|webp)$')
          .hasMatch(name)) {
        final file = File('${directory.path}/$name');
        if (await file.exists()) {
          await _sendFile(request, file, name.split('.').last);
        } else {
          response.statusCode = HttpStatus.notFound;
        }
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } on IOException {
      // A viewer can cancel a request when swiping away or seeking.
    } finally {
      try {
        await response.close();
      } on IOException {
        // The client has already closed the connection.
      }
    }
  }

  Future<void> _sendFile(
    HttpRequest request,
    File file,
    String extension,
  ) async {
    final response = request.response;
    final size = await file.length();
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.contentType = ContentType.parse(
      extension == 'mp4'
          ? 'video/mp4'
          : 'image/${extension == 'jpg' ? 'jpeg' : extension}',
    );
    var start = 0;
    var end = size - 1;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (range != null) {
      final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
      final first = int.tryParse(match?.group(1) ?? '');
      final last = int.tryParse(match?.group(2) ?? '');
      start = first ?? (size - (last ?? 0)).clamp(0, size);
      if (first != null && last != null && last < end) end = last;
      if (match == null || start > end || start >= size) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        return;
      }
      response.statusCode = HttpStatus.partialContent;
      response.headers
          .set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
    }
    response.contentLength = end - start + 1;
    if (request.method == 'GET') {
      await response.addStream(file.openRead(start, end + 1));
    }
  }
}
