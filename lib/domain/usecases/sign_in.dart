import '../repositories/session_repository.dart';

class SignIn {
  const SignIn(this._repository);
  final SessionRepository _repository;

  Future<void> call() => _repository.signIn();
}
