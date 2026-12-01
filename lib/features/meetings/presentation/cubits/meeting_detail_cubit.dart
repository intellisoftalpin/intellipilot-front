// Underscore-prefixed fields are clearer than `{required this._repo}` in
// the public constructor — silence the lint at file scope.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/io/file_picker.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/core/network/sse/project_events_service.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/activity/data/dtos/activity_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';

sealed class MeetingDetailState {
  const MeetingDetailState();
}

final class MeetingDetailLoading extends MeetingDetailState {
  const MeetingDetailLoading();
}

final class MeetingDetailFailed extends MeetingDetailState {
  const MeetingDetailFailed(this.failure);
  final AppFailure failure;
}

/// The meeting is gone — deleted here or by someone else.
final class MeetingDetailDeleted extends MeetingDetailState {
  const MeetingDetailDeleted();
}

final class MeetingDetailLoaded extends MeetingDetailState {
  const MeetingDetailLoaded(this.meeting, {this.saving = false});
  final Meeting meeting;

  /// A write is in flight; edit actions disable themselves meanwhile.
  final bool saving;
}

/// Loads one meeting and performs every edit on it. Edits return their
/// failure (null on success) so the page can show it where the user acted;
/// the state always holds the latest meeting the server returned.
class MeetingDetailCubit extends Cubit<MeetingDetailState> {
  MeetingDetailCubit({
    required MeetingsRepository repo,
    required this.meetingId,
    ProjectEventsService? events,
    CallRepository? calls,
    Stream<MeEvent>? meEvents,
  }) : _repo = repo,
       _events = events,
       _calls = calls,
       super(const MeetingDetailLoading()) {
    _meSub = meEvents?.listen(_onMeEvent);
  }

  StreamSubscription<MeEvent>? _meSub;

  /// The call of this meeting went live or ended: refresh its live state
  /// (meetings without a project have no project feed to say so).
  void _onMeEvent(MeEvent e) {
    final relevant = switch (e) {
      MeetingLiveChanged(:final meetingId) => meetingId == this.meetingId,
      MeEventsGap() => true,
      _ => false,
    };
    if (relevant && meeting != null) unawaited(load(quiet: true));
  }

  final MeetingsRepository _repo;
  final CallRepository? _calls;
  final String meetingId;
  final ProjectEventsService? _events;

  /// The project's live feed, once the meeting is known to have a project.
  /// Meetings without one have no live feed yet; they refresh on navigation.
  StreamSubscription<LiveEvent>? _sub;
  String? _watchedProject;

  void _watch(String? projectId) {
    if (projectId == _watchedProject) return;
    unawaited(_sub?.cancel());
    _sub = null;
    _watchedProject = projectId;
    if (projectId != null) _sub = _events?.watch(projectId).listen(_onEvent);
  }

  Meeting? get meeting => switch (state) {
    MeetingDetailLoaded(:final meeting) => meeting,
    _ => null,
  };

  Future<void> load({bool quiet = false}) async {
    if (!quiet) emit(const MeetingDetailLoading());
    final res = await _repo.get(meetingId);
    if (isClosed) return;
    res.when(
      ok: (m) {
        _watch(m.projectId);
        emit(MeetingDetailLoaded(m));
      },
      err: (f) {
        if (f is NotFoundFailure && quiet) {
          emit(const MeetingDetailDeleted());
        } else if (!quiet || state is! MeetingDetailLoaded) {
          emit(MeetingDetailFailed(f));
        }
      },
    );
  }

  Future<AppFailure?> _write(
    Future<Result<Meeting, AppFailure>> Function() call,
  ) async {
    final current = meeting;
    if (current != null) emit(MeetingDetailLoaded(current, saving: true));
    final res = await call();
    if (isClosed) return null;
    final failure = res.failureOrNull;
    if (failure == null) {
      final m = res.valueOrNull!;
      _watch(m.projectId);
      emit(MeetingDetailLoaded(m));
      return null;
    }
    if (failure is ConflictFailure) {
      // Someone else saved first: show their version; the caller reports
      // the conflict so the user can redo the edit on top of it.
      await load(quiet: true);
    } else if (current != null) {
      emit(MeetingDetailLoaded(current));
    }
    return failure;
  }

  /// Applies [body] under the meeting's current revision — to this
  /// occurrence only, or ([MeetingApply.following]) to the later ones too.
  Future<AppFailure?> update(
    UpdateMeetingRequest body, {
    MeetingApply apply = MeetingApply.thisMeeting,
  }) {
    final current = meeting;
    if (current == null) return Future.value(const UnknownFailure());
    return _write(
      () => _repo.update(
        meetingId,
        body: body,
        etag: current.etag,
        apply: apply,
      ),
    );
  }

  Future<AppFailure?> saveSummary(String markdown) =>
      update(UpdateMeetingRequest(summary: markdown));

  Future<AppFailure?> saveTranscript(String text) =>
      update(UpdateMeetingRequest(transcript: text));

  Future<AppFailure?> link(MeetingLinkKind kind, String targetId) =>
      _write(() => _repo.link(meetingId, kind, targetId));

  Future<AppFailure?> unlink(MeetingLinkKind kind, String targetId) =>
      _write(() => _repo.unlink(meetingId, kind, targetId));

  Future<AppFailure?> importText(MeetingTextTarget target, PickedFile file) =>
      _write(
        () => _repo.importText(
          meetingId,
          target: target,
          file: file,
        ),
      );

  Future<AppFailure?> deleteArtifact(String attachmentId) async {
    final res = await _repo.deleteArtifact(meetingId, attachmentId);
    final failure = res.failureOrNull;
    if (failure == null) await load(quiet: true);
    return failure;
  }

  /// Deletes the whole meeting (and its files) — with
  /// [MeetingApply.following], the later occurrences of its series too.
  Future<AppFailure?> deleteMeeting({
    MeetingApply apply = MeetingApply.thisMeeting,
  }) async {
    final res = await _repo.delete(meetingId, apply: apply);
    final failure = res.failureOrNull;
    if (failure == null && !isClosed) emit(const MeetingDetailDeleted());
    return failure;
  }

  /// Replaces the guest code (moderators); guests with the old one can no
  /// longer join.
  Future<AppFailure?> regenerateGuestCode() async {
    final calls = _calls;
    if (calls == null) return const UnknownFailure();
    final res = await calls.regenerateGuestCode(meetingId);
    if (isClosed) return null;
    return res.when(
      ok: (code) {
        final current = meeting;
        if (current != null && state is MeetingDetailLoaded) {
          emit(
            MeetingDetailLoaded(
              current.withGuestCode(code),
              saving: (state as MeetingDetailLoaded).saving,
            ),
          );
        }
        return null;
      },
      err: (f) => f,
    );
  }

  Future<SignedDownload?> sign(String attachmentId) async =>
      (await _repo.signUrl(meetingId, attachmentId)).valueOrNull;

  /// A file finished uploading: pick up the new artifact list.
  Future<void> artifactAdded() => load(quiet: true);

  void _onEvent(LiveEvent e) {
    if (e.isControl) {
      unawaited(load(quiet: true));
      return;
    }
    if (e.payload['meeting_id'] != meetingId) return;
    switch (e.payload['event']) {
      case 'meeting.deleted':
        if (!isClosed) emit(const MeetingDetailDeleted());
      case 'meeting.updated':
        // Our own writes already hold the server's answer; a refetch of an
        // equal version is harmless, and a newer one is what we want.
        final current = meeting;
        if (current == null || state is! MeetingDetailLoaded) return;
        if ((state as MeetingDetailLoaded).saving) return;
        unawaited(load(quiet: true));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _meSub?.cancel();
    return super.close();
  }
}
