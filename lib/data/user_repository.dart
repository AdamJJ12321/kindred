import 'package:cloud_firestore/cloud_firestore.dart';

/// Lowercase so "Ana" and "ana" cannot both exist. Mirrored in firestore.rules.
String normalizeUsername(String input) => input.trim().toLowerCase();

/// Returns what is wrong with [input], or null when it can be used.
String? usernameError(String input) =>
    RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(normalizeUsername(input))
    ? null
    : 'Usernames need 3 to 20 letters, numbers, or underscores.';

class UsernameTakenException implements Exception {
  const UsernameTakenException();
  static const message = 'That username is taken. Try another one.';
  @override
  String toString() => message;
}

class UserRepository {
  UserRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;
  final FirebaseFirestore _firestore;

  Stream<DocumentSnapshot<Map<String, dynamic>>> watchProfile(String userId) =>
      _firestore.collection('users').doc(userId).snapshots();
  Future<DocumentSnapshot<Map<String, dynamic>>> getProfile(String userId) =>
      _firestore.collection('users').doc(userId).get();
  Future<void> upsertProfile(String userId, Map<String, dynamic> data) =>
      _firestore
          .collection('users')
          .doc(userId)
          .set(data, SetOptions(merge: true));

  Future<bool> isUsernameAvailable(String input) async => !(await _firestore
          .collection('usernames')
          .doc(normalizeUsername(input))
          .get())
      .exists;

  Future<bool> hasUsername(String userId) async =>
      (await getProfile(userId)).data()?['username'] != null;

  /// Reserves usernames/{name} and saves it on the profile together. The rules
  /// reject either write alone, so two people can never share a username.
  Future<void> claimUsername(String userId, String input) {
    final username = normalizeUsername(input);
    final claim = _firestore.collection('usernames').doc(username);
    return _firestore.runTransaction((transaction) async {
      if ((await transaction.get(claim)).exists) {
        throw const UsernameTakenException();
      }
      transaction.set(claim, {'uid': userId});
      transaction.set(_firestore.collection('users').doc(userId), {
        'username': username,
      }, SetOptions(merge: true));
    });
  }
}
