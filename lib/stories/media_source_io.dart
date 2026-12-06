import 'dart:io';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

class MediaSource {
  MediaSource._(this.controller, this._folder);
  final VideoPlayerController controller;
  final Directory _folder;

  static Future<MediaSource> open(
    Uint8List bytes, {
    required String extension,
    required String mimeType,
  }) async {
    final folder = await Directory.systemTemp.createTemp('kindred');
    final file = File('${folder.path}/clip.$extension');
    await file.writeAsBytes(bytes);
    return MediaSource._(VideoPlayerController.file(file), folder);
  }

  Future<void> dispose() async {
    await controller.dispose();
    try {
      await _folder.delete(recursive: true);
    } on FileSystemException {
      // The system clears its temporary folder later.
    }
  }
}
