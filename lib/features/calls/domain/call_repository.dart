import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';

/// The server side of a meeting's call: tokens, roster, moderation, chat.
/// Media never goes through here — see `CallMedia`.
abstract interface class CallRepository {
  /// Signs a token for the meeting's room. Fails with a [ConflictFailure]
  /// coded `calls_disabled` when the instance has no calls configured.
  Future<Result<CallJoinInfo, AppFailure>> join(String meetingId);

  /// Who is in the call right now.
  Future<Result<CallRoster, AppFailure>> roster(String meetingId);

  /// A moderator action; the server performs it on the media server.
  Future<Result<Unit, AppFailure>> moderate(
    String meetingId,
    CallModerationRequest request,
  );

  /// The current call's chat so far (for someone joining late).
  Future<Result<List<CallChatMessage>, AppFailure>> chat(String meetingId);

  /// Stores [text] and relays it to everyone in the call.
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String meetingId,
    String text,
  );

  /// Replaces the meeting's guest code; returns the new one.
  Future<Result<String, AppFailure>> regenerateGuestCode(String meetingId);
}
