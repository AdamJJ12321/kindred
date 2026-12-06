import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'media_source_io.dart'
    if (dart.library.js_interop) 'media_source_web.dart';

/// Plays an audio or video attachment, downloading it on the first press.
class EvidenceMediaPlayer extends StatefulWidget {
  const EvidenceMediaPlayer({
    super.key,
    required this.isVideo,
    required this.fileName,
    required this.mimeType,
    required this.load,
  });
  final bool isVideo;
  final String fileName;
  final String mimeType;
  final Future<Uint8List> Function() load;

  @override
  State<EvidenceMediaPlayer> createState() => _EvidenceMediaPlayerState();
}

class _EvidenceMediaPlayerState extends State<EvidenceMediaPlayer> {
  MediaSource? _source;
  bool _loading = false;
  bool _failed = false;

  @override
  void dispose() {
    _source?.dispose().ignore();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    MediaSource? source;
    try {
      source = await MediaSource.open(
        await widget.load(),
        extension: widget.fileName.split('.').last.toLowerCase(),
        mimeType: widget.mimeType,
      );
      await source.controller.initialize();
    } catch (_) {
      source?.dispose().ignore();
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) {
      source.dispose().ignore();
      return;
    }
    setState(() {
      _source = source;
      _loading = false;
    });
    // A browser may refuse to start by itself; the Play button still works.
    source.controller.play().ignore();
  }

  static String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final source = _source;
    if (source == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: _loading ? null : _start,
              icon: Icon(
                widget.isVideo ? Icons.play_circle_outline : Icons.graphic_eq,
              ),
              label: Text(
                _loading
                    ? 'Loading…'
                    : widget.isVideo
                    ? 'Play video'
                    : 'Play audio',
              ),
            ),
            if (_failed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'This file could not be played here. Press to try again.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    }
    final controller = source.controller;
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final total = value.duration.inMilliseconds < 1
            ? 1
            : value.duration.inMilliseconds;
        return Column(
          children: [
            if (widget.isVideo)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: VideoPlayer(controller),
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: value.isPlaying ? 'Pause' : 'Play',
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: () =>
                      value.isPlaying ? controller.pause() : controller.play(),
                ),
                Expanded(
                  child: Slider(
                    value: value.position.inMilliseconds
                        .clamp(0, total)
                        .toDouble(),
                    max: total.toDouble(),
                    semanticFormatterCallback: (v) =>
                        _time(Duration(milliseconds: v.round())),
                    onChanged: (v) =>
                        controller.seekTo(Duration(milliseconds: v.round())),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text(
                    '${_time(value.position)} / ${_time(value.duration)}',
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
