// Underscore-prefixed fields are clearer than `{required this._repo}` in
// the public constructor — silence the lint at file scope.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';

/// Where a guest is on the join page.
enum GuestStage {
  /// Looking up the code.
  loading,

  /// No meeting has this code (any more).
  invalidLink,

  /// The instance has no calls configured.
  unavailable,

  /// The lookup failed (network, server) — see [GuestJoinState.failure].
  loadFailed,

  /// Entering the name.
  name,

  /// Picking devices before asking to join.
  prejoin,

  /// Asking to join.
  requesting,

  /// In the lobby, until a host lets the guest in.
  waiting,

  /// A host declined.
  rejected,

  /// The lobby request is gone (not polled for too long, or the server
  /// restarted).
  expired,

  /// Let in: the call screen takes over with [GuestJoinState.admission].
  admitted,

  /// The guest left the call (or it ended for him).
  left,
}

class GuestJoinState extends Equatable {
  const GuestJoinState({
    this.stage = GuestStage.loading,
    this.info,
    this.name = '',
    this.options = const CallJoinOptions(),
    this.admission,
    this.failure,
  });

  final GuestStage stage;

  /// The meeting behind the code, once loaded.
  final GuestMeetingInfo? info;

  /// The guest's cleaned name.
  final String name;

  /// The devices chosen before asking to join.
  final CallJoinOptions options;

  /// What the guest was admitted with (stage [GuestStage.admitted]).
  final GuestJoin? admission;

  /// Why the last step failed: the lookup ([GuestStage.loadFailed]) or the
  /// join request (shown on the name or device step).
  final AppFailure? failure;

  String get title => admission?.meetingTitle ?? info?.title ?? '';

  GuestJoinState _to(
    GuestStage stage, {
    GuestMeetingInfo? info,
    String? name,
    CallJoinOptions? options,
    GuestJoin? admission,
    AppFailure? failure,
  }) => GuestJoinState(
    stage: stage,
    info: info ?? this.info,
    name: name ?? this.name,
    options: options ?? this.options,
    admission: admission,
    failure: failure,
  );

  @override
  List<Object?> get props => [stage, info, name, options, admission, failure];
}

/// A guest's way into a meeting's call by its [code]: the meeting, his name,
/// the join request and — for lobby meetings — the wait until a host lets
/// him in. The call itself runs in a `CallCubit`.
class GuestJoinCubit extends Cubit<GuestJoinState> {
  GuestJoinCubit({
    required GuestRepository guests,
    required this.code,
    this.pollInterval = const Duration(seconds: 3),
  }) : _guests = guests,
       super(const GuestJoinState());

  final GuestRepository _guests;
  final String code;

  /// How often a waiting request is polled. The server keeps requests
  /// alive for a minute without polls; polling is exempt from its per-address
  /// rate limit.
  final Duration pollInterval;

  Timer? _poll;
  bool _polling = false;

  /// The lobby request being waited on.
  String? _requestId;

  /// Bumped whenever a request is started or abandoned, so late answers of
  /// an old one are ignored.
  int _attempt = 0;

  /// Looks up the meeting behind [code].
  Future<void> load() async {
    emit(state._to(GuestStage.loading));
    final res = await _guests.meeting(code);
    if (isClosed) return;
    res.when(
      ok: (info) => emit(
        state._to(
          info.callsEnabled ? GuestStage.name : GuestStage.unavailable,
          info: info,
        ),
      ),
      err: (f) => emit(
        state._to(
          f is NotFoundFailure ? GuestStage.invalidLink : GuestStage.loadFailed,
          failure: f,
        ),
      ),
    );
  }

  /// Takes the guest's name and moves on to the devices. False when the
  /// name is empty or too long.
  bool submitName(String raw) {
    final name = cleanGuestName(raw);
    if (name == null) return false;
    emit(state._to(GuestStage.prejoin, name: name));
    return true;
  }

  /// Back from the devices to the name.
  void editName() {
    if (state.stage == GuestStage.prejoin) emit(state._to(GuestStage.name));
  }

  /// Asks to join with the chosen devices.
  Future<void> request(CallJoinOptions options) async {
    if (state.stage != GuestStage.prejoin) return;
    final attempt = ++_attempt;
    emit(state._to(GuestStage.requesting, options: options));
    final res = await _guests.join(code, state.name);
    if (isClosed || attempt != _attempt) return;
    res.when(ok: _onStatus, err: _onRequestFailed);
  }

  void _onRequestFailed(AppFailure f) {
    final next = switch (f) {
      ConflictFailure() => GuestStage.unavailable,
      NotFoundFailure() => GuestStage.invalidLink,
      ValidationFailure() => GuestStage.name,
      _ => GuestStage.prejoin,
    };
    emit(state._to(next, failure: f));
  }

  void _onStatus(GuestJoinStatus s) {
    switch (s.status) {
      case GuestRequestStatus.admitted:
        final join = s.join;
        if (join == null) {
          // Admitted without join data cannot happen; treat it as gone.
          _stopPolling();
          emit(state._to(GuestStage.expired));
          return;
        }
        _stopPolling();
        emit(state._to(GuestStage.admitted, admission: join));
      case GuestRequestStatus.rejected:
        _stopPolling();
        emit(state._to(GuestStage.rejected));
      case GuestRequestStatus.waiting:
        final id = s.requestId;
        if (id == null) {
          _stopPolling();
          emit(state._to(GuestStage.expired));
          return;
        }
        if (state.stage != GuestStage.waiting) {
          emit(state._to(GuestStage.waiting));
        }
        _startPolling(id);
    }
  }

  void _startPolling(String requestId) {
    _requestId = requestId;
    if (_poll != null) return;
    final attempt = _attempt;
    _poll = Timer.periodic(
      pollInterval,
      (_) => unawaited(_pollOnce(requestId, attempt)),
    );
  }

  Future<void> _pollOnce(String requestId, int attempt) async {
    if (_polling) return;
    _polling = true;
    try {
      final res = await _guests.poll(requestId);
      if (isClosed || attempt != _attempt) return;
      if (state.stage != GuestStage.waiting) return;
      res.when(
        ok: _onStatus,
        err: (f) {
          if (f is NotFoundFailure) {
            _stopPolling();
            emit(state._to(GuestStage.expired));
          }
          // Anything else (rate limit, a network hiccup) is passing: the
          // next poll tries again, and the request lives for a minute.
        },
      );
    } finally {
      _polling = false;
    }
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Withdraws the waiting request, best-effort: unanswered, the server
  /// still drops it once nobody polls it.
  void _withdraw() {
    final id = _requestId;
    _requestId = null;
    if (id != null) unawaited(_guests.cancel(id));
  }

  /// Stops waiting and goes back to the devices; the request is withdrawn
  /// so moderators no longer see it.
  void cancel() {
    if (state.stage != GuestStage.waiting &&
        state.stage != GuestStage.requesting) {
      return;
    }
    _attempt++;
    _stopPolling();
    if (state.stage == GuestStage.waiting) _withdraw();
    emit(state._to(GuestStage.prejoin));
  }

  /// After a refusal, an expired request or leaving: back to the devices
  /// to ask again.
  void tryAgain() {
    _attempt++;
    _stopPolling();
    emit(state._to(GuestStage.prejoin));
  }

  /// The guest left the call, or it ended for him.
  void leftCall() {
    if (state.stage == GuestStage.admitted) emit(state._to(GuestStage.left));
  }

  @override
  Future<void> close() {
    // Leaving the page while waiting withdraws the request too.
    if (state.stage == GuestStage.waiting) _withdraw();
    _stopPolling();
    return super.close();
  }
}
