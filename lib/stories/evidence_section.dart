import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../data/evidence_file.dart';
import '../data/story_details.dart';
import '../data/story_repository.dart';
import 'evidence_sheet.dart';
import 'media_player.dart';

/// A story's evidence. [ownerId] is set only when the viewer is the creator,
/// who can then add, edit, reorder, and delete it.
class EvidenceSection extends StatefulWidget {
  const EvidenceSection({
    super.key,
    required this.storyId,
    required this.repository,
    required this.defaultType,
    this.ownerId,
  });
  final String storyId;
  final FirestoreStoryRepository repository;
  final String defaultType;
  final String? ownerId;

  @override
  State<EvidenceSection> createState() => _EvidenceSectionState();
}

class _EvidenceSectionState extends State<EvidenceSection> {
  late final _stream = widget.repository.watchEvidence(widget.storyId);

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save changes. Check your connection and retry.',
          ),
        ),
      );
    }
  }

  static String _name(Map<String, dynamic> data) =>
      data['fileName'] as String? ??
      (data['kind'] == 'other'
          ? 'Written source'
          : displayLabel(data['kind'], fallback: 'Evidence'));

  Future<void> _add(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    var order = 0;
    for (final doc in docs) {
      final value = doc.data()['order'];
      if (value is int && value >= order) order = value + 1;
    }
    final drafts = <EvidenceDraft>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EvidenceSheet(
        drafts: drafts,
        defaultType: widget.defaultType,
        onSave: (draft, onProgress) async {
          await widget.repository.addEvidence(
            storyId: widget.storyId,
            uploadedBy: widget.ownerId!,
            draft: draft,
            order: order,
            recordHistory: true,
            onProgress: onProgress,
          );
          order++;
        },
      ),
    );
  }

  Future<void> _edit(QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
    final data = doc.data();
    final details = await showEvidenceDetails(
      context,
      title: 'Edit evidence',
      caption: data['caption'] as String? ?? '',
      sourceNote: data['sourceNote'] as String? ?? '',
      evidenceType: data['evidenceType'] as String? ?? widget.defaultType,
    );
    if (details == null) return;
    await _try(
      () => widget.repository.editEvidence(
        storyId: widget.storyId,
        evidenceId: doc.id,
        editorId: widget.ownerId!,
        name: _name(data),
        before: data,
        after: {
          'caption': details.caption,
          'sourceNote': details.sourceNote,
          'evidenceType': details.evidenceType,
        },
      ),
    );
  }

  Future<void> _delete(QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
    final data = doc.data();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete evidence?'),
        content: Text('${_name(data)} will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _try(
      () => widget.repository.deleteEvidence(
        storyId: widget.storyId,
        evidenceId: doc.id,
        editorId: widget.ownerId!,
        name: _name(data),
        storagePath: data['storagePath'] as String?,
        chunkCount: data['chunkCount'] as int? ?? 0,
      ),
    );
  }

  Future<void> _move(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    int from,
    int to,
  ) async {
    if (from == to) return;
    final ids = docs.map((doc) => doc.id).toList();
    ids.insert(to, ids.removeAt(from));
    await _try(
      () => widget.repository.reorderEvidence(
        storyId: widget.storyId,
        editorId: widget.ownerId!,
        evidenceIds: ids,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Card(
            child: ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('Evidence unavailable'),
              subtitle: Text(
                'You may not have permission to view this evidence.',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          );
        }
        final docs = snapshot.data!.docs;
        final isOwner = widget.ownerId != null;
        return Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                title: const Text(
                  'Evidence',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: docs.isEmpty
                    ? const Text('No evidence attached yet')
                    : null,
                trailing: isOwner
                    ? TextButton.icon(
                        onPressed: () => _add(docs),
                        icon: const Icon(Icons.add),
                        label: const Text('Add'),
                      )
                    : null,
              ),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) => _move(docs, from, to),
                children: [
                  for (var i = 0; i < docs.length; i++)
                    KeyedSubtree(
                      key: ValueKey(docs[i].id),
                      child: _item(docs, i, isOwner),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _item(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    int index,
    bool isOwner,
  ) {
    final doc = docs[index];
    final data = doc.data();
    final kind = data['kind'];
    final bytes = data['bytes'];
    String? text(String key) {
      final value = data[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final lines = [
      if (text('evidenceType') != null) displayLabel(data['evidenceType']),
      if (text('caption') != null) text('caption')!,
      if (text('sourceNote') != null) 'Source: ${text('sourceNote')}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bytes is Blob && kind == 'photograph')
          Semantics(
            button: true,
            label: 'View ${_name(data)}',
            child: GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => Dialog.fullscreen(
                  child: Scaffold(
                    appBar: AppBar(title: Text(_name(data))),
                    body: InteractiveViewer(
                      child: Center(child: Image.memory(bytes.bytes)),
                    ),
                  ),
                ),
              ),
              child: Image.memory(
                bytes.bytes,
                height: 220,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        if (data['chunkCount'] is int)
          EvidenceMediaPlayer(
            isVideo: kind == 'video',
            fileName: _name(data),
            mimeType: data['mimeType'] as String? ?? '',
            load: () => widget.repository.loadMedia(
              widget.storyId,
              doc.id,
              data['sizeBytes'] as int,
            ),
          ),
        ListTile(
          leading: Icon(evidenceIcon(kind)),
          title: Text(_name(data)),
          subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
          trailing: !isOwner
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: 'Evidence actions',
                      onSelected: (action) => switch (action) {
                        'edit' => _edit(doc),
                        'up' => _move(docs, index, index - 1),
                        'down' => _move(docs, index, index + 1),
                        _ => _delete(doc),
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit details'),
                        ),
                        if (index > 0)
                          const PopupMenuItem(
                            value: 'up',
                            child: Text('Move up'),
                          ),
                        if (index < docs.length - 1)
                          const PopupMenuItem(
                            value: 'down',
                            child: Text('Move down'),
                          ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete evidence'),
                        ),
                      ],
                    ),
                    if (docs.length > 1)
                      ReorderableDragStartListener(
                        index: index,
                        child: const Icon(
                          Icons.drag_handle,
                          semanticLabel: 'Reorder',
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
