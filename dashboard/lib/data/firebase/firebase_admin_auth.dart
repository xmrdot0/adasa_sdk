import 'package:firebase_auth/firebase_auth.dart';

import '../auth.dart';

class FirebaseAdminAuth implements AdminAuth {
  FirebaseAdminAuth(this._auth);

  final FirebaseAuth _auth;

  @override
  Stream<String?> get userId =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  Future<void> signIn(String email, String password) => _run(
    () => _auth.signInWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> createAccount(String email, String password) => _run(
    () =>
        _auth.createUserWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> signOut() => _auth.signOut();

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(error.message ?? error.code);
    }
  }
}
