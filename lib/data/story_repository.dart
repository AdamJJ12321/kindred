import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'evidence_file.dart';
import 'story_details.dart';

class FirestoreStoryRepository {
  FirestoreStoryRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  /// Public published stories for Explore. Sorted client-side so a missing
  /// composite index cannot blank the feed.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchPublicStories() {
    return _firestore
        .collection('stories')
        .where('visibility', isEqualTo: 'public')
        .where('status', isEqualTo: 'published')
        .snapshots()
        .map((snapshot) {
          final docs = [...snapshot.docs];
          docs.sort((a, b) {
            final aTime = a.data()['createdAt'];
            final bTime = b.data()['createdAt'];
            if (aTime is Timestamp && bTime is Timestamp) {
              return bTime.compareTo(aTime);
            }
            return 0;
          });
          return docs;
        });
  }

  /// All stories owned by [creatorId], including private/drafts.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchStoriesForCreator(String creatorId) {
    return _firestore
        .collection('stories')
        .where('creatorId', isEqualTo: creatorId)
        .snapshots()
        .map((snapshot) {
          final docs = [...snapshot.docs];
          docs.sort((a, b) {
            final aTime = a.data()['updatedAt'] ?? a.data()['createdAt'];
            final bTime = b.data()['updatedAt'] ?? b.data()['createdAt'];
            if (aTime is Timestamp && bTime is Timestamp) {
              return bTime.compareTo(aTime);
            }
            return 0;
          });
          return docs;
        });
  }

  /// Stories [uid] owns plus private/family stories relatives share with them.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> watchFamilyStories(
    String uid,
  ) => mergeLists(
    watchStoriesForCreator(uid),
    // Rules only allow familyMemberIds reads for these visibilities, so a query
    // without the visibility filter is rejected as permission-denied.
    _firestore
        .collection('stories')
        .where('status', isEqualTo: 'published')
        .where('visibility', whereIn: ['private', 'family'])
        .where('familyMemberIds', arrayContains: uid)
        .snapshots()
        .map((snapshot) => snapshot.docs),
    (doc) => doc.id,
  );

  Future<DocumentReference<Map<String, dynamic>>> createStory({
    required String creatorId,
    required String title,
    required String description,
    required String storyType,
    required String evidenceType,
    String visibility = 'public',
    String status = 'published',
    String? creatorUsername,
    String sourceNotes = '',
    Map<String, dynamic>? date,
    List<Map<String, dynamic>> locations = const [],
    List<String> familyIds = const [],
    List<String> familyMemberIds = const [],
  }) {
    final now = FieldValue.serverTimestamp();
    // Private stories are creator + family members listed on the doc.
    final members = <String>{...familyMemberIds};
    if (visibility == 'private' || visibility == 'family') {
      members.add(creatorId);
    }
    return _firestore.collection('stories').add({
      'creatorId': creatorId,
      'creatorUsername': ?creatorUsername,
      'title': title,
      'description': description,
      'storyType': storyType,
      'evidenceType': evidenceType,
      'visibility': visibility,
      'status': status,
      'familyIds': familyIds,
      'familyMemberIds': members.toList(),
      'relatedStoryIds': <String>[],
      'createdAt': now,
      'updatedAt': now,
      'sourceNotes': sourceNotes,
      'date': ?date,
      'locations': locations,
      if (status == 'published') 'publishedAt': now,
    });
  }

  Future<void> updateStory(String storyId, Map<String, dynamic> data) {
    return _firestore.collection('stories').doc(storyId).update({
      ...data,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  DocumentReference<Map<String, dynamic>> _story(String storyId) =>
      _firestore.collection('stories').doc(storyId);

  DocumentReference<Map<String, dynamic>> _evidence(
    String storyId,
    String evidenceId,
  ) => _story(storyId).collection('evidence').doc(evidenceId);

  Stream<DocumentSnapshot<Map<String, dynamic>>> watchStory(String storyId) =>
      _story(storyId).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> watchHistory(String storyId) =>
      _story(storyId)
          .collection('history')
          .orderBy('editedAt', descending: true)
          .snapshots();

  /// Adds a history entry to [batch], so it is saved together with the edit.
  void _record(
    WriteBatch batch,
    String storyId,
    String editorId,
    String summary, {
    List<Map<String, String>> changes = const [],
    Map<String, dynamic> storyData = const {},
  }) {
    final now = FieldValue.serverTimestamp();
    batch.update(_story(storyId), {
      ...storyData,
      'updatedAt': now,
      'editedAt': now,
    });
    batch.set(_story(storyId).collection('history').doc(), {
      'editedBy': editorId,
      'editedAt': now,
      'summary': summary,
      'changes': [
        for (final change in changes) {...change}..remove('key'),
      ],
    });
  }

  /// Saves the fields of [after] that differ from [before] with a record of
  /// what they were. A null value removes the field.
  Future<void> editStory({
    required String storyId,
    required String editorId,
    required Map<String, dynamic> before,
    required Map<String, dynamic> after,
    String? creatorUsername,
  }) async {
    final changes = describeChanges(before, after);
    if (changes.isEmpty) return;
    final batch = _firestore.batch();
    _record(
      batch,
      storyId,
      editorId,
      'Edited ${changes.map((c) => c['field']!.toLowerCase()).join(', ')}',
      changes: changes,
      storyData: {
        for (final change in changes)
          change['key']!: after[change['key']] ?? FieldValue.delete(),
        'creatorUsername': ?creatorUsername,
        if (after['status'] == 'published' && before['publishedAt'] == null)
          'publishedAt': FieldValue.serverTimestamp(),
      },
    );
    await batch.commit();
  }

  Future<void> publishStory(String storyId) => updateStory(storyId, {
    'status': 'published',
    'publishedAt': FieldValue.serverTimestamp(),
  });

  Future<void> setVisibility(String storyId, String visibility) {
    return _firestore.collection('stories').doc(storyId).update({
      'visibility': visibility,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Saves a file inside Firestore, so it follows the story's privacy rules.
  /// The project has no Firebase Storage bucket. Photos and documents fit in
  /// the evidence document; audio and video go in its `chunks`.
  Future<void> addEvidence({
    required String storyId,
    required String uploadedBy,
    required EvidenceDraft draft,
    int order = 0,
    bool recordHistory = false,
    void Function(double fraction)? onProgress,
  }) async {
    final ref = _evidence(storyId, draft.id);
    final file = draft.file;
    var chunkCount = 0;
    if (file != null && file.isMedia) {
      chunkCount = (file.bytes.length / maxEvidenceBytes).ceil();
      for (var i = 0; i < chunkCount; i++) {
        onProgress?.call(i / chunkCount);
        final start = i * maxEvidenceBytes;
        await ref.collection('chunks').doc('$i').set({
          'index': i,
          'bytes': Blob(
            file.bytes.sublist(
              start,
              min(start + maxEvidenceBytes, file.bytes.length),
            ),
          ),
        });
      }
    }
    final batch = _firestore.batch();
    batch.set(ref, {
      'kind': file?.kind ?? 'other',
      'uploadedBy': uploadedBy,
      'order': order,
      'evidenceType': draft.evidenceType,
      if (draft.caption.trim().isNotEmpty) 'caption': draft.caption.trim(),
      if (draft.sourceNote.trim().isNotEmpty)
        'sourceNote': draft.sourceNote.trim(),
      if (file != null) ...{
        'fileName': file.name,
        'mimeType': file.mimeType,
        if (file.isMedia) ...{
          'chunkCount': chunkCount,
          'sizeBytes': file.bytes.length,
        } else
          'bytes': Blob(file.bytes),
      },
    });
    if (recordHistory) {
      _record(batch, storyId, uploadedBy, 'Added evidence: ${draft.name}');
    }
    await batch.commit();
    onProgress?.call(1);
  }

  /// Downloads an audio or video attachment.
  Future<Uint8List> loadMedia(
    String storyId,
    String evidenceId,
    int sizeBytes,
  ) async {
    final chunks = await _evidence(
      storyId,
      evidenceId,
    ).collection('chunks').orderBy('index').get();
    final builder = BytesBuilder(copy: false);
    for (final chunk in chunks.docs) {
      builder.add((chunk.data()['bytes'] as Blob).bytes);
    }
    if (builder.length != sizeBytes) {
      throw StateError('The attachment is incomplete.');
    }
    return builder.takeBytes();
  }

  Future<void> editEvidence({
    required String storyId,
    required String evidenceId,
    required String editorId,
    required String name,
    required Map<String, dynamic> before,
    required Map<String, dynamic> after,
  }) async {
    final changes = describeChanges(before, after, evidence: true);
    if (changes.isEmpty) return;
    final batch = _firestore.batch();
    batch.update(_evidence(storyId, evidenceId), {
      for (final change in changes) change['key']!: after[change['key']],
    });
    _record(batch, storyId, editorId, 'Edited evidence: $name',
        changes: changes);
    await batch.commit();
  }

  Future<void> deleteEvidence({
    required String storyId,
    required String evidenceId,
    required String editorId,
    required String name,
    String? storagePath,
    int chunkCount = 0,
  }) async {
    if (storagePath?.isNotEmpty == true) {
      await FirebaseStorage.instance.ref(storagePath).delete();
    }
    final ref = _evidence(storyId, evidenceId);
    final batch = _firestore.batch();
    for (var i = 0; i < chunkCount; i++) {
      batch.delete(ref.collection('chunks').doc('$i'));
    }
    batch.delete(ref);
    _record(batch, storyId, editorId, 'Deleted evidence: $name');
    await batch.commit();
  }

  Future<void> reorderEvidence({
    required String storyId,
    required String editorId,
    required List<String> evidenceIds,
  }) async {
    final batch = _firestore.batch();
    for (var i = 0; i < evidenceIds.length; i++) {
      batch.update(_evidence(storyId, evidenceIds[i]), {'order': i});
    }
    _record(batch, storyId, editorId, 'Reordered evidence');
    await batch.commit();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchEvidence(String storyId) =>
      _firestore
          .collection('stories')
          .doc(storyId)
          .collection('evidence')
          .orderBy('order')
          .snapshots();
}

/// Emits both lists combined, without duplicate ids, once each has loaded.
Stream<List<T>> mergeLists<T>(
  Stream<List<T>> first,
  Stream<List<T>> second,
  String Function(T) idOf,
) {
  List<T>? a;
  List<T>? b;
  final subscriptions = <StreamSubscription<List<T>>>[];
  late final StreamController<List<T>> controller;
  void emit() {
    if (a == null || b == null) return;
    final ids = a!.map(idOf).toSet();
    controller.add([...a!, ...b!.where((item) => ids.add(idOf(item)))]);
  }

  controller = StreamController<List<T>>(
    onListen: () {
      subscriptions.add(
        first.listen((v) {
          a = v;
          emit();
        }, onError: controller.addError),
      );
      subscriptions.add(
        second.listen((v) {
          b = v;
          emit();
        }, onError: controller.addError),
      );
    },
    onCancel: () => Future.wait(subscriptions.map((s) => s.cancel())),
  );
  return controller.stream;
}
