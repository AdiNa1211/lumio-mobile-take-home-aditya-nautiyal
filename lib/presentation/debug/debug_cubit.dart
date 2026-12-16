import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/device/device_info_channel.dart';
import '../../lumio_homework_server.dart';

class DebugState extends Equatable {
  const DebugState({
    required this.online,
    required this.stats,
    required this.selected,
    this.expanded = true,
    this.device,
  });

  final bool online;
  final String stats;
  final String selected;
  final bool expanded;

  /// Comes from the native platform channel; null until it answers.
  final String? device;

  DebugState copyWith({
    bool? online,
    String? stats,
    String? selected,
    bool? expanded,
    String? device,
  }) => DebugState(
    online: online ?? this.online,
    stats: stats ?? this.stats,
    selected: selected ?? this.selected,
    expanded: expanded ?? this.expanded,
    device: device ?? this.device,
  );

  @override
  List<Object?> get props => [online, stats, selected, expanded, device];
}

/// Debug-only, so it talks to the fake server directly.
class DebugCubit extends Cubit<DebugState> {
  DebugCubit(
    this._server, {
    DeviceInfoChannel deviceInfo = const DeviceInfoChannel(),
    void Function()? onBackOnline,
    Duration poll = const Duration(milliseconds: 500),
  }) : _onBackOnline = onBackOnline,
       super(
         DebugState(
           online: _server.online,
           stats: _server.stats.toString(),
           selected: _server.conversationIds.first,
         ),
       ) {
    // stats has no stream to listen to, so just check it twice a second
    _timer = Timer.periodic(poll, (_) => _sync());
    _loadDevice(deviceInfo);
  }

  final FakeChatServer _server;

  /// Plays the part of a connectivity listener in a real app.
  final void Function()? _onBackOnline;
  late final Timer _timer;
  int _peerCount = 0;

  List<String> get conversationIds => _server.conversationIds;

  Future<void> _loadDevice(DeviceInfoChannel channel) async {
    final info = await channel.read();
    if (info != null && !isClosed) emit(state.copyWith(device: '$info'));
  }

  void _sync() => emit(
    state.copyWith(online: _server.online, stats: _server.stats.toString()),
  );

  void setOnline(bool value) {
    _server.online = value;
    if (value) _onBackOnline?.call();
    _sync();
  }

  void expireToken() {
    _server.expireAccessTokenNow();
    _sync();
  }

  void revokeRefreshToken() {
    _server.revokeRefreshToken();
    _sync();
  }

  void select(String conversationId) =>
      emit(state.copyWith(selected: conversationId));

  void peerSends() {
    _server.peerSends(state.selected, 'Debug message #${++_peerCount}');
    _sync();
  }

  void toggleExpanded() => emit(state.copyWith(expanded: !state.expanded));

  @override
  Future<void> close() {
    _timer.cancel();
    return super.close();
  }
}
