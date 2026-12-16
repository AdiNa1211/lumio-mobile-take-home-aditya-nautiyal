import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/session_status.dart';
import '../../domain/repositories/session_repository.dart';
import '../../domain/usecases/sign_in.dart';

class SessionState extends Equatable {
  const SessionState({
    required this.status,
    this.signingIn = false,
    this.error,
  });

  final SessionStatus status;
  final bool signingIn;
  final String? error;

  SessionState copyWith({
    SessionStatus? status,
    bool? signingIn,
    String? error,
  }) => SessionState(
    status: status ?? this.status,
    signingIn: signingIn ?? this.signingIn,
    error: error,
  );

  @override
  List<Object?> get props => [status, signingIn, error];
}

/// Keeps track of the session for the sign-in screen.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit(SessionRepository repository)
    : _signIn = SignIn(repository),
      super(SessionState(status: repository.status)) {
    _sub = repository.statusChanges.listen(
      (s) => emit(state.copyWith(status: s)),
    );
  }

  final SignIn _signIn;
  late final StreamSubscription<SessionStatus> _sub;

  Future<void> signIn() async {
    if (state.signingIn) return;
    emit(state.copyWith(signingIn: true));
    try {
      await _signIn();
      emit(state.copyWith(signingIn: false));
    } catch (_) {
      emit(
        state.copyWith(
          signingIn: false,
          error: "Couldn't reach the server. Please try again.",
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
