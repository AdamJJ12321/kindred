import 'dart:async';

import 'package:app/data/auth_repository.dart';
import 'package:app/data/story_repository.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('family stories wait for both queries and drop duplicates', () async {
    final own = StreamController<List<String>>();
    final shared = StreamController<List<String>>();
    final result = mergeLists(own.stream, shared.stream, (id) => id);
    final emitted = <List<String>>[];
    final subscription = result.listen(emitted.add);
    own.add(['mine']);
    await pumpEventQueue();
    expect(emitted, isEmpty);
    shared.add(['mine', 'relative']);
    await pumpEventQueue();
    expect(emitted.single, ['mine', 'relative']);
    await subscription.cancel();
  });

  test('failed password sign-in points at Google', () {
    for (final code in ['invalid-credential', 'email-already-in-use']) {
      expect(
        authErrorMessage(FirebaseAuthException(code: code)),
        contains('sign in with Google please'),
      );
    }
  });
}
