import 'dart:js_interop';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

class MediaSource {
  MediaSource._(this.controller, this._url);
  final VideoPlayerController controller;
  final String _url;

  static Future<MediaSource> open(
    Uint8List bytes, {
    required String extension,
    required String mimeType,
  }) async {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    return MediaSource._(VideoPlayerController.networkUrl(Uri.parse(url)), url);
  }

  Future<void> dispose() async {
    await controller.dispose();
    web.URL.revokeObjectURL(_url);
  }
}
