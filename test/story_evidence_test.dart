import 'package:app/data/evidence_file.dart';
import 'package:app/data/story_details.dart';
import 'package:app/data/story_repository.dart';
import 'package:app/main.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart' show Uint8List, listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreStoryRepository repository;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repository = FirestoreStoryRepository(firestore: db);
    await db.doc('stories/s').set({
      'creatorId': 'ana',
      'creatorUsername': 'ana_1',
      'title': 'The market',
      'description': 'A fire.',
      'storyType': 'local',
      'evidenceType': 'oral_account',
      'sourceNotes': 'Told by Lina',
      'visibility': 'public',
      'status': 'published',
      'publishedAt': Timestamp.now(),
      'date': {'kind': 'approximate', 'precision': 'decade', 'start': '1960'},
      'locations': [
        {'label': 'Oakland, California', 'precision': 'city'},
        {'label': 'West · Nevada', 'precision': 'region'},
      ],
    });
  });

  Future<List<Map<String, dynamic>>> history() async =>
      (await db.collection('stories/s/history').get()).docs
          .map((doc) => doc.data())
          .toList();

  Future<List<String>> evidenceNames() async =>
      (await repository.watchEvidence('s').first).docs
          .map((doc) => doc.data()['caption'] as String)
          .toList();

  Future<void> addWritten(String caption, int order) => repository.addEvidence(
    storyId: 's',
    uploadedBy: 'ana',
    draft: EvidenceDraft(caption: caption),
    order: order,
  );

  Future<void> open(WidgetTester tester, {required String viewer}) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final doc = await db.doc('stories/s').get();
    await tester.pumpWidget(
      MaterialApp(
        home: StoryDetail(
          story: Story(
            storyId: 's',
            title: 'Loading',
            description: '',
            type: 'Local',
            evidence: '',
            date: '',
            location: '',
            creator: '',
            visibility: '',
            data: doc.data()!,
          ),
          repository: repository,
          viewerId: viewer,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('dates show only as much detail as is known', () {
    String label(Map<String, dynamic> map) => StoryDate.fromMap(map)!.label;
    expect(
      label({'kind': 'exact', 'precision': 'day', 'start': '1968-06-04'}),
      'June 4, 1968',
    );
    expect(
      label({'kind': 'approximate', 'precision': 'decade', 'start': '1960'}),
      'About 1960s',
    );
    expect(
      label({'precision': 'year', 'start': '1965', 'end': '1968'}),
      '1965 to 1968',
    );
    // Saved by earlier versions of the app.
    expect(label({'kind': 'approximate', 'start': '1968-06-01'}), 'About June 1968');
    expect(label({'kind': 'exact', 'start': '1968-06-04'}), 'June 4, 1968');
    expect(StoryDate.fromMap(null), isNull);
    expect(dateValue(DateTime(1968, 6, 4), 'month'), '1968-06');
    expect(dateValue(DateTime(1968, 6, 4), 'decade'), '1960');
  });

  test('audio and video types and sizes are checked', () {
    expect(EvidenceFile.media('a.MP3', Uint8List(4)).kind, 'audio');
    expect(EvidenceFile.media('a.mov', Uint8List(4)).kind, 'video');
    for (final (name, size) in [
      ('a.exe', 4),
      ('a.mp3', 0),
      ('a.mp4', maxMediaBytes + 1),
    ]) {
      expect(
        () => EvidenceFile.checkMedia(name, size),
        throwsA(isA<EvidenceFileException>()),
      );
    }
  });

  test('a clip is split up, put back together, and fully deleted', () async {
    final bytes = Uint8List.fromList([
      for (var i = 0; i < maxEvidenceBytes * 2 + 5; i++) i % 251,
    ]);
    final draft = EvidenceDraft(file: EvidenceFile.media('talk.mp3', bytes));
    Future<void> add() =>
        repository.addEvidence(storyId: 's', uploadedBy: 'ana', draft: draft);
    await add();
    await add(); // A retry must not leave a duplicate.
    final saved = (await db.collection('stories/s/evidence').get()).docs.single;
    expect(saved.data()['kind'], 'audio');
    expect(saved.data()['chunkCount'], 3);
    expect(saved.data().containsKey('bytes'), isFalse);
    final loaded = await repository.loadMedia('s', saved.id, bytes.length);
    expect(listEquals(loaded, bytes), isTrue);
    await saved.reference.collection('chunks').doc('1').delete();
    await expectLater(
      repository.loadMedia('s', saved.id, bytes.length),
      throwsStateError,
    );
    await repository.deleteEvidence(
      storyId: 's',
      evidenceId: saved.id,
      editorId: 'ana',
      name: 'talk.mp3',
      chunkCount: 3,
    );
    expect((await db.collection('stories/s/evidence').get()).docs, isEmpty);
    expect((await saved.reference.collection('chunks').get()).docs, isEmpty);
    expect((await history()).single['summary'], 'Deleted evidence: talk.mp3');
  });

  test('editing saves only what changed and what it was before', () async {
    final before = (await db.doc('stories/s').get()).data()!;
    await repository.editStory(
      storyId: 's',
      editorId: 'ana',
      before: before,
      after: {...before},
    );
    expect(await history(), isEmpty);
    await repository.editStory(
      storyId: 's',
      editorId: 'ana',
      before: before,
      after: {...before, 'title': 'The market fire', 'date': null},
    );
    final story = (await db.doc('stories/s').get()).data()!;
    expect(story['title'], 'The market fire');
    expect(story.containsKey('date'), isFalse);
    expect(story['editedAt'], isNotNull);
    final entry = (await history()).single;
    expect(entry['editedBy'], 'ana');
    expect(entry['changes'], [
      {'field': 'Title', 'before': 'The market', 'after': 'The market fire'},
      {'field': 'Date', 'before': 'About 1960s', 'after': ''},
    ]);
  });

  testWidgets('readers see the details but cannot change them', (tester) async {
    await addWritten('First', 0);
    await open(tester, viewer: 'ben');
    expect(find.text('The market'), findsOneWidget);
    expect(find.text('@ana_1'), findsOneWidget);
    expect(find.text('About 1960s'), findsOneWidget);
    expect(
      find.text('Oakland, California (city)\nWest · Nevada (region)'),
      findsOneWidget,
    );
    expect(find.text('Told by Lina'), findsOneWidget);
    expect(find.byTooltip('Edit story'), findsNothing);
    expect(find.byTooltip('Evidence actions'), findsNothing);
    expect(find.text('Edit history'), findsNothing);
  });

  testWidgets('the creator can reorder, edit, and delete evidence', (
    tester,
  ) async {
    await addWritten('First', 0);
    await addWritten('Second', 1);
    await open(tester, viewer: 'ana');

    await tester.tap(find.byTooltip('Evidence actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Move up'), findsNothing);
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(await evidenceNames(), ['Second', 'First']);

    await tester.tap(find.byTooltip('Evidence actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Caption'), 'Better');
    await tester.enterText(
      find.widgetWithText(TextField, 'Source note'),
      'City archive',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await evidenceNames(), ['Better', 'First']);
    expect(find.textContaining('Source: City archive'), findsOneWidget);

    await tester.tap(find.byTooltip('Evidence actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete evidence'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await evidenceNames(), hasLength(2));
    await tester.tap(find.byTooltip('Evidence actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete evidence'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await evidenceNames(), ['Better']);

    await tester.tap(find.text('Edit history'));
    await tester.pumpAndSettle();
    expect(find.text('Reordered evidence'), findsOneWidget);
    expect(find.text('Edited evidence: Written source'), findsOneWidget);
    expect(find.text('Deleted evidence: Written source'), findsOneWidget);
    expect(find.text('Before: Second'), findsOneWidget);
  });

  testWidgets('the creator can add a written source', (tester) async {
    await open(tester, viewer: 'ana');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Choose audio'), findsOneWidget);
    expect(find.text('Choose video'), findsOneWidget);
    await tester.tap(find.text('Add a written source'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Caption'), 'Letter');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(await evidenceNames(), ['Letter']);
    expect((await history()).single['summary'], 'Added evidence: Written source');
  });

  testWidgets('editing a story keeps its details and shows the change', (
    tester,
  ) async {
    await open(tester, viewer: 'ana');
    await tester.tap(find.byTooltip('Edit story'));
    await tester.pumpAndSettle();
    expect(find.text('1960s'), findsOneWidget);
    expect(find.text('Told by Lina'), findsOneWidget);
    expect(find.text('city: Oakland, California'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Story title'), 'New');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    final changes = (await history()).single['changes'] as List;
    expect(changes, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
