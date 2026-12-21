/// Signing in to the dashboard. What an account may then see is
/// [ReplayRepository.access].
///
/// @docImport 'replay_repository.dart';
library;

abstract interface class AdminAuth {
  /// The signed-in account's ID, or null when signed out. Gives the current
  /// state at once, then every change.
  Stream<String?> get userId;

  /// Throws an [AuthFailure].
  Future<void> signIn(String email, String password);

  /// Throws an [AuthFailure]. A new account has no access until it is given.
  Future<void> createAccount(String email, String password);

  Future<void> signOut();
}

/// Why signing in failed, in words to show.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
