import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// Firestore documents hold at most 1 MiB, so leave room for the other fields.
const maxEvidenceBytes = 900 * 1024;

/// Audio and video are split across several Firestore documents. The limit
/// keeps them from using up the database's storage and download allowance.
const maxMediaBytes = 15 * 1024 * 1024;

const audioMimeTypes = <String, String>{
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'flac': 'audio/flac',
};
const videoMimeTypes = <String, String>{
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
  '3gp': 'video/3gpp',
};

class EvidenceFileException implements Exception {
  const EvidenceFileException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A photo, document, or audio or video clip that is small enough to save with its story.
class EvidenceFile {
  const EvidenceFile({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });
  final String name;
  final Uint8List bytes;
  final String mimeType;

  bool get isImage => mimeType.startsWith('image/');
  bool get isMedia =>
      mimeType.startsWith('audio/') || mimeType.startsWith('video/');

  String get kind => isImage
      ? 'photograph'
      : isMedia
      ? mimeType.split('/').first
      : 'document';

  /// Returns the type of an audio or video file, or throws when it cannot be
  /// added. Takes only the size, so a huge video is refused before it is read.
  static String checkMedia(String name, int size) {
    final extension = name.split('.').last.toLowerCase();
    final mimeType = audioMimeTypes[extension] ?? videoMimeTypes[extension];
    if (mimeType == null) {
      throw EvidenceFileException('$name is not a supported audio or video.');
    }
    if (size == 0) throw EvidenceFileException('$name is empty.');
    if (size > maxMediaBytes) {
      throw EvidenceFileException(
        '$name is too large. Audio and video must be under 15 MB.',
      );
    }
    return mimeType;
  }

  static EvidenceFile media(String name, Uint8List bytes) => EvidenceFile(
    name: name,
    bytes: bytes,
    mimeType: checkMedia(name, bytes.length),
  );

  static Future<EvidenceFile> photo(String name, Uint8List bytes) async =>
      EvidenceFile(
        name: name,
        bytes: await shrinkPhoto(name, bytes),
        mimeType: 'image/jpeg',
      );

  static EvidenceFile document(String name, Uint8List bytes) {
    if (bytes.length > maxEvidenceBytes) {
      throw EvidenceFileException(
        '$name is too large. Documents must be under 900 KB.',
      );
    }
    return EvidenceFile(
      name: name,
      bytes: bytes,
      mimeType: switch (name.split('.').last.toLowerCase()) {
        'pdf' => 'application/pdf',
        'doc' => 'application/msword',
        'docx' =>
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        _ => 'application/octet-stream',
      },
    );
  }
}

/// Evidence that has been chosen but not saved yet. [id] stays the same when a
/// failed save is retried, so a retry never leaves a duplicate.
class EvidenceDraft {
  EvidenceDraft({
    this.file,
    this.caption = '',
    this.sourceNote = '',
    this.evidenceType = 'oral_account',
  });
  final String id = _newId();
  final EvidenceFile? file;
  String caption;
  String sourceNote;
  String evidenceType;

  String get name => file?.name ?? 'Written source';

  static String _newId() {
    const letters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < 20; i++)
        letters.codeUnitAt(random.nextInt(letters.length)),
    ]);
  }
}

/// Re-encodes a photo as a JPEG under [maxEvidenceBytes]. This also drops the
/// photo's embedded metadata, such as the GPS position it was taken at.
Future<Uint8List> shrinkPhoto(String name, Uint8List bytes) async {
  for (final side in [1600, 1200, 800]) {
    final ui.Image image;
    try {
      image = await _decode(bytes, side);
    } catch (_) {
      throw EvidenceFileException('$name could not be read as a photo.');
    }
    final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final jpeg = img.encodeJpg(
      img.Image.fromBytes(
        width: image.width,
        height: image.height,
        bytes: pixels!.buffer,
        bytesOffset: pixels.offsetInBytes,
        numChannels: 4,
      ),
      quality: 80,
    );
    image.dispose();
    if (jpeg.length <= maxEvidenceBytes) return jpeg;
  }
  throw EvidenceFileException('$name is too large to add.');
}

Future<ui.Image> _decode(Uint8List bytes, int maxSide) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (width, height) {
      final longest = width > height ? width : height;
      if (longest <= maxSide) return const ui.TargetImageSize();
      return width > height
          ? ui.TargetImageSize(width: maxSide)
          : ui.TargetImageSize(height: maxSide);
    },
  );
  final source = (await codec.getNextFrame()).image;
  codec.dispose();
  // JPEG has no transparency, so put see-through images on white.
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
    ..drawImage(source, ui.Offset.zero, ui.Paint());
  final picture = recorder.endRecording();
  final flattened = await picture.toImage(source.width, source.height);
  picture.dispose();
  source.dispose();
  return flattened;
}
