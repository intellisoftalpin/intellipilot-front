import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';

/// The call screen's server side for an admitted guest: the token he was
/// admitted with, chat through his guest token, and nothing that needs an
/// account (roster, moderation, lobby, guest code).
class GuestCallRepository implements CallRepository {
  GuestCallRepository(this._guests, {this.admission});

  final GuestRepository _guests;

  /// What the guest was admitted with; null until a moderator (or a direct
  /// meeting) let him in.
  GuestJoin? admission;

  static const _forbidden = ForbiddenFailure();

  @override
  Future<Result<CallJoinInfo, AppFailure>> join(String meetingId) async {
    final a = admission;
    return a == null ? const Err(_forbidden) : Ok(a.callJoinInfo);
  }

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(
    String meetingId,
  ) async {
    final a = admission;
    return a == null ? const Err(_forbidden) : _guests.chat(a.guestToken);
  }

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String meetingId,
    String text,
  ) async {
    final a = admission;
    return a == null
        ? const Err(_forbidden)
        : _guests.sendChat(a.guestToken, text);
  }

  @override
  Future<Result<CallRoster, AppFailure>> roster(String meetingId) async =>
      const Err(_forbidden);

  @override
  Future<Result<Unit, AppFailure>> moderate(
    String meetingId,
    CallModerationRequest request,
  ) async => const Err(_forbidden);

  @override
  Future<Result<CallRecording?, AppFailure>> setRecording(
    String meetingId, {
    required bool start,
  }) async => const Err(_forbidden);

  @override
  Future<Result<List<CallLobbyRequest>, AppFailure>> lobby(
    String meetingId,
  ) async => const Err(_forbidden);

  @override
  Future<Result<Unit, AppFailure>> decideLobby(
    String meetingId,
    String requestId, {
    required bool admit,
  }) async => const Err(_forbidden);

  @override
  Future<Result<String, AppFailure>> regenerateGuestCode(
    String meetingId,
  ) async => const Err(_forbidden);
}
