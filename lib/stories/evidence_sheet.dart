import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../data/evidence_file.dart';
import '../data/story_details.dart';

IconData evidenceIcon(Object? kind) => switch (kind) {
  'photograph' => Icons.photo_outlined,
  'audio' => Icons.graphic_eq,
  'video' => Icons.videocam_outlined,
  'document' => Icons.description_outlined,
  _ => Icons.notes_outlined,
};

enum _Pick { photos, audio, video, documents }

/// Chooses, describes, and orders evidence. [drafts] is changed in place.
/// Without [onSave] the sheet just closes; with it, Done saves the drafts.
class EvidenceSheet extends StatefulWidget {
  const EvidenceSheet({
    super.key,
    required this.drafts,
    required this.defaultType,
    this.onSave,
  });
  final List<EvidenceDraft> drafts;
  final String defaultType;

  /// Saves one draft. [onProgress] receives the fraction sent.
  final Future<void> Function(
    EvidenceDraft draft,
    void Function(double) onProgress,
  )?
  onSave;

  @override
  State<EvidenceSheet> createState() => _EvidenceSheetState();
}

class _EvidenceSheetState extends State<EvidenceSheet> {
  bool _picking = false;
  bool _saving = false;
  double _progress = 0;
  String? _error;

  bool get _busy => _picking || _saving;

  Future<void> _pick(_Pick what) async {
    setState(() {
      _picking = true;
      _error = null;
    });
    final media = what == _Pick.audio || what == _Pick.video;
    String? error;
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        // Phones read large clips only after their size is checked.
        withData: !media || kIsWeb,
        type: switch (what) {
          // These open the phone's photo library instead of its files.
          _Pick.photos => FileType.image,
          _Pick.video => FileType.video,
          // FileType.audio would open the iPhone music library.
          _Pick.audio || _Pick.documents => FileType.custom,
        },
        allowedExtensions: switch (what) {
          _Pick.audio => audioMimeTypes.keys.toList(),
          _Pick.documents => ['pdf', 'doc', 'docx'],
          _ => null,
        },
      );
      for (final picked in result?.files ?? <PlatformFile>[]) {
        try {
          if (media) EvidenceFile.checkMedia(picked.name, picked.size);
          final bytes =
              picked.bytes ??
              (media && !kIsWeb ? await picked.xFile.readAsBytes() : null);
          if (bytes == null) {
            error = '${picked.name} could not be read.';
            continue;
          }
          final file = switch (what) {
            _Pick.photos => await EvidenceFile.photo(picked.name, bytes),
            _Pick.documents => EvidenceFile.document(picked.name, bytes),
            _ => EvidenceFile.media(picked.name, bytes),
          };
          widget.drafts.add(
            EvidenceDraft(file: file, evidenceType: widget.defaultType),
          );
        } on EvidenceFileException catch (e) {
          error = e.message;
        }
      }
    } catch (e) {
      error = 'Could not open your files: $e';
    }
    if (mounted) {
      setState(() {
        _picking = false;
        _error = error;
      });
    }
  }

  Future<void> _addWritten() async {
    final details = await showEvidenceDetails(
      context,
      title: 'Written source',
      evidenceType: widget.defaultType,
    );
    if (details == null || !mounted) return;
    if (details.caption.isEmpty && details.sourceNote.isEmpty) return;
    setState(
      () => widget.drafts.add(
        EvidenceDraft(
          caption: details.caption,
          sourceNote: details.sourceNote,
          evidenceType: details.evidenceType,
        ),
      ),
    );
  }

  Future<void> _edit(EvidenceDraft draft) async {
    final details = await showEvidenceDetails(
      context,
      title: draft.name,
      caption: draft.caption,
      sourceNote: draft.sourceNote,
      evidenceType: draft.evidenceType,
    );
    if (details == null || !mounted) return;
    setState(() {
      draft.caption = details.caption;
      draft.sourceNote = details.sourceNote;
      draft.evidenceType = details.evidenceType;
    });
  }

  Future<void> _done() async {
    final save = widget.onSave;
    if (save != null) {
      setState(() {
        _saving = true;
        _error = null;
      });
      try {
        while (widget.drafts.isNotEmpty) {
          await save(widget.drafts.first, (fraction) {
            if (mounted) setState(() => _progress = fraction);
          });
          widget.drafts.removeAt(0);
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _saving = false;
            _error =
                '${widget.drafts.first.name} could not be saved. Check your connection and try again.';
          });
        }
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  Widget _button(IconData icon, String label, VoidCallback onPressed) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          onPressed: _busy ? null : onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Evidence', style: TextStyle(fontWeight: FontWeight.bold)),
          const Text('Audio and video can be up to 15 MB each.'),
          const SizedBox(height: 12),
          _button(
            Icons.add_photo_alternate_outlined,
            'Choose photos',
            () => _pick(_Pick.photos),
          ),
          _button(Icons.graphic_eq, 'Choose audio', () => _pick(_Pick.audio)),
          _button(
            Icons.videocam_outlined,
            'Choose video',
            () => _pick(_Pick.video),
          ),
          _button(
            Icons.upload_file,
            'Choose documents',
            () => _pick(_Pick.documents),
          ),
          _button(Icons.notes_outlined, 'Add a written source', _addWritten),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (widget.drafts.isNotEmpty)
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) {
                if (_busy) return;
                setState(
                  () => widget.drafts.insert(to, widget.drafts.removeAt(from)),
                );
              },
              children: [
                for (final (i, draft) in widget.drafts.indexed)
                  _draftTile(i, draft),
              ],
            ),
          const SizedBox(height: 16),
          if (_saving) ...[
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 8),
          ],
          FilledButton(
            onPressed: _busy ? null : _done,
            child: Text(
              _picking
                  ? 'Adding…'
                  : _saving
                  ? 'Saving…'
                  : 'Done',
            ),
          ),
        ],
      ),
    ),
  );

  Widget _draftTile(int index, EvidenceDraft draft) {
    final file = draft.file;
    return ListTile(
      key: ValueKey(draft.id),
      contentPadding: EdgeInsets.zero,
      leading: file != null && file.isImage
          ? Image.memory(file.bytes, width: 48, height: 48, fit: BoxFit.cover)
          : Icon(evidenceIcon(file?.kind)),
      title: Text(draft.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          displayLabel(draft.evidenceType),
          if (draft.caption.isNotEmpty) draft.caption,
          if (file != null) '${(file.bytes.length / 1024).ceil()} KB',
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Edit details',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy ? null : () => _edit(draft),
          ),
          IconButton(
            tooltip: 'Remove file',
            icon: const Icon(Icons.close),
            onPressed: _busy
                ? null
                : () => setState(() => widget.drafts.remove(draft)),
          ),
          ReorderableDragStartListener(
            index: index,
            child: const Icon(Icons.drag_handle, semanticLabel: 'Reorder'),
          ),
        ],
      ),
    );
  }
}

typedef EvidenceDetails = ({
  String caption,
  String sourceNote,
  String evidenceType,
});

Future<EvidenceDetails?> showEvidenceDetails(
  BuildContext context, {
  required String title,
  String caption = '',
  String sourceNote = '',
  String evidenceType = 'oral_account',
}) => showDialog<EvidenceDetails>(
  context: context,
  builder: (_) => _EvidenceDetailsDialog(
    title: title,
    caption: caption,
    sourceNote: sourceNote,
    evidenceType: evidenceType,
  ),
);

class _EvidenceDetailsDialog extends StatefulWidget {
  const _EvidenceDetailsDialog({
    required this.title,
    required this.caption,
    required this.sourceNote,
    required this.evidenceType,
  });
  final String title;
  final String caption;
  final String sourceNote;
  final String evidenceType;

  @override
  State<_EvidenceDetailsDialog> createState() => _EvidenceDetailsDialogState();
}

class _EvidenceDetailsDialogState extends State<_EvidenceDetailsDialog> {
  late final _caption = TextEditingController(text: widget.caption);
  late final _sourceNote = TextEditingController(text: widget.sourceNote);
  late String _type = evidenceTypes.containsKey(widget.evidenceType)
      ? widget.evidenceType
      : 'oral_account';

  @override
  void dispose() {
    _caption.dispose();
    _sourceNote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Evidence type'),
            items: [
              for (final MapEntry(:key, :value) in evidenceTypes.entries)
                DropdownMenuItem(value: key, child: Text(value)),
            ],
            onChanged: (v) => setState(() => _type = v!),
          ),
          TextField(
            controller: _caption,
            maxLines: null,
            decoration: const InputDecoration(labelText: 'Caption'),
          ),
          TextField(
            controller: _sourceNote,
            maxLines: null,
            decoration: const InputDecoration(
              labelText: 'Source note',
              hintText: 'Where did this come from?',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          caption: _caption.text.trim(),
          sourceNote: _sourceNote.text.trim(),
          evidenceType: _type,
        )),
        child: const Text('Save'),
      ),
    ],
  );
}
