import 'dart:math';

import 'package:app/data/evidence_file.dart';
import 'package:app/data/user_repository.dart';
import 'package:app/main.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('large photos shrink to fit in Firestore', (tester) async {
    await tester.runAsync(() async {
      final random = Random(1);
      final noisy = img.Image(width: 2400, height: 1800);
      for (final pixel in noisy) {
        pixel.setRgb(random.nextInt(256), random.nextInt(256), 0);
      }
      final source = img.encodeJpg(noisy, quality: 95);
      expect(source.length, greaterThan(maxEvidenceBytes));
      final file = await EvidenceFile.photo('big.jpg', source);
      expect(file.bytes.length, lessThanOrEqualTo(maxEvidenceBytes));
      final decoded = img.decodeJpg(file.bytes)!;
      expect(decoded.width / decoded.height, closeTo(4 / 3, 0.01));
    });
  });

  testWidgets('transparent images become white and keep colors', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final source = img.Image(width: 40, height: 20, numChannels: 4);
      for (final pixel in source) {
        if (pixel.x < 20) {
          pixel.setRgba(255, 0, 0, 255);
        } else {
          pixel.setRgba(0, 0, 0, 0);
        }
      }
      final file = await EvidenceFile.photo('a.png', img.encodePng(source));
      final out = img.decodeJpg(file.bytes)!;
      expect((out.width, out.height), (40, 20));
      expect(out.getPixel(4, 10).r, greaterThan(230));
      expect(out.getPixel(4, 10).g, lessThan(30));
      expect(out.getPixel(36, 10).g, greaterThan(240));
    });
  });

  testWidgets('unreadable photos and large documents are refused', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await expectLater(
        EvidenceFile.photo('bad.jpg', Uint8List(10)),
        throwsA(isA<EvidenceFileException>()),
      );
      expect(
        () => EvidenceFile.document('a.pdf', Uint8List(maxEvidenceBytes + 1)),
        throwsA(isA<EvidenceFileException>()),
      );
    });
  });

  test('username format', () {
    expect(usernameError(' Ana_1 '), isNull);
    expect(normalizeUsername(' Ana_1 '), 'ana_1');
    for (final bad in ['', 'ab', 'a b c', 'ana!', 'a' * 21]) {
      expect(usernameError(bad), isNotNull);
    }
  });

  testWidgets('sign-up asks for a username and checks it', (tester) async {
    await tester.pumpWidget(const KindredApp());
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in or create account'));
    await tester.pumpAndSettle();
    expect(find.text('Username'), findsNothing);
    await tester.tap(find.text('New to Kindred? Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Username'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(find.text(usernameError('')!), findsOneWidget);
  });

  testWidgets('story form has the location hint and photo picker', (
    tester,
  ) async {
    await tester.pumpWidget(const KindredApp());
    await tester.tap(find.text('Create').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share a story'));
    await tester.pumpAndSettle();
    final hint = find.text(
      'Press here to add location after filling in details',
    );
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(hint, 300, scrollable: list);
    expect(hint, findsOneWidget);
    final photos = find.text('Add photos, audio, video or documents');
    await tester.scrollUntilVisible(photos, 300, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(photos);
    await tester.pumpAndSettle();
    expect(find.text('Choose photos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
