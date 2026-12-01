import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';

/// Demo mode has no media server and no guest codes: every code is
/// unknown, and joining answers like an instance without calls.
class DemoGuestRepository implements GuestRepository {
  static const _disabled = ConflictFailure(
    problem: Problem(
      type: 'https://intellipilot.dev/problems/calls_disabled',
      title: 'Calls are not available',
      status: 409,
    ),
  );

  @override
  Future<Result<GuestMeetingInfo, AppFailure>> meeting(String code) async =>
      const Err(NotFoundFailure());

  @override
  Future<Result<GuestJoinStatus, AppFailure>> join(
    String code,
    String name,
  ) async => const Err(_disabled);

  @override
  Future<Result<GuestJoinStatus, AppFailure>> poll(String requestId) async =>
      const Err(NotFoundFailure());

  @override
  Future<Result<Unit, AppFailure>> cancel(String requestId) async =>
      const Ok(Unit.instance);

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(
    String guestToken,
  ) async => const Ok([]);

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String guestToken,
    String text,
  ) async => const Err(_disabled);
}
