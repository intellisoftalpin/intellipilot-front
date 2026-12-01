import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';

/// Demo mode has no media server: every call request answers the way an
/// instance without calls configured does.
class DemoCallRepository implements CallRepository {
  static const _disabled = ConflictFailure(
    problem: Problem(
      type: 'https://intellipilot.dev/problems/calls_disabled',
      title: 'Calls are not available',
      status: 409,
    ),
  );

  @override
  Future<Result<CallJoinInfo, AppFailure>> join(String meetingId) async =>
      const Err(_disabled);

  @override
  Future<Result<CallRoster, AppFailure>> roster(String meetingId) async =>
      const Err(_disabled);

  @override
  Future<Result<Unit, AppFailure>> moderate(
    String meetingId,
    CallModerationRequest request,
  ) async => const Err(_disabled);

  @override
  Future<Result<CallRecording?, AppFailure>> setRecording(
    String meetingId, {
    required bool start,
  }) async => const Err(_disabled);

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(
    String meetingId,
  ) async => const Ok([]);

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String meetingId,
    String text,
  ) async => const Err(_disabled);

  @override
  Future<Result<List<CallLobbyRequest>, AppFailure>> lobby(
    String meetingId,
  ) async => const Ok([]);

  @override
  Future<Result<Unit, AppFailure>> decideLobby(
    String meetingId,
    String requestId, {
    required bool admit,
  }) async => const Err(_disabled);

  @override
  Future<Result<String, AppFailure>> regenerateGuestCode(
    String meetingId,
  ) async => const Err(_disabled);
}
