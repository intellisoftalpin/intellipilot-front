import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';

/// The public guest endpoints: no account, the meeting's code instead.
abstract interface class GuestRepository {
  /// The meeting behind [code]; a [NotFoundFailure] for an unknown code.
  Future<Result<GuestMeetingInfo, AppFailure>> meeting(String code);

  /// Asks to join with [name]: admitted at once (direct meetings) or
  /// waiting in the lobby. Fails with a [ConflictFailure] when calls are
  /// off, a [ValidationFailure] for a bad name and a [RateLimitedFailure]
  /// when asking too often or the lobby is full.
  Future<Result<GuestJoinStatus, AppFailure>> join(String code, String name);

  /// Polls a lobby request; polling keeps it alive. A [NotFoundFailure]
  /// once it is gone.
  Future<Result<GuestJoinStatus, AppFailure>> poll(String requestId);

  /// Withdraws a lobby request (the guest stopped waiting), so moderators
  /// no longer see it.
  Future<Result<Unit, AppFailure>> cancel(String requestId);

  /// The current call's chat, for an admitted guest.
  Future<Result<List<CallChatMessage>, AppFailure>> chat(String guestToken);

  /// Sends a chat message as the admitted guest.
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String guestToken,
    String text,
  );
}
