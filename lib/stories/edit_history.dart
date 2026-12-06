import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../data/story_details.dart';
import '../data/story_repository.dart';

/// Every change to a story. Only its creator can read this, because earlier
/// versions can hold details the creator has since removed.
class EditHistoryPage extends StatefulWidget {
  const EditHistoryPage({
    super.key,
    required this.storyId,
    required this.repository,
    required this.editor,
  });
  final String storyId;
  final FirestoreStoryRepository repository;
  final String editor;

  @override
  State<EditHistoryPage> createState() => _EditHistoryPageState();
}

class _EditHistoryPageState extends State<EditHistoryPage> {
  late final _stream = widget.repository.watchHistory(widget.storyId);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Edit history')),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const ListTile(
            leading: Icon(Icons.cloud_off_outlined),
            title: Text('Edit history could not be loaded'),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return const ListTile(title: Text('No edits yet'));
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [for (final doc in docs) _entry(context, doc.data())],
        );
      },
    ),
  );

  Widget _entry(BuildContext context, Map<String, dynamic> data) {
    final at = data['editedAt'];
    final changes = (data['changes'] as List? ?? const []).whereType<Map>();
    String shown(Object? text) =>
        text is String && text.isNotEmpty ? text : '(empty)';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              data['summary'] as String? ?? 'Edited',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              '${widget.editor} · ${at is Timestamp ? formatDateTime(at.toDate()) : 'Just now'}',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            for (final change in changes) ...[
              const SizedBox(height: 10),
              Text(
                '${change['field']}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text('Before: ${shown(change['before'])}'),
              Text('After: ${shown(change['after'])}'),
            ],
          ],
        ),
      ),
    );
  }
}

String formatDateTime(DateTime date) {
  final d = date.toLocal();
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${formatDate(isoDate(d), 'day')}, $hour:'
      '${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}
