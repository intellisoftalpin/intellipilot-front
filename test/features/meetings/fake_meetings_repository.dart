import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/io/large_upload.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/activity/data/dtos/activity_dtos.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';

MeetingListItem meetingRow(
  String id,
  DateTime date, {
  String? title,
  String? projectId = 'p1',
  MeetingTime? start,
  MeetingTime? end,
  DateTime? startsAt,
  DateTime? liveSince,
  String? seriesId,
  String timezone = 'UTC',
}) => MeetingListItem(
  id: id,
  projectId: projectId,
  title: title ?? id,
  startTime: start,
  endTime: end,
  date: date,
  timezone: timezone,
  startsAt: startsAt,
  liveSince: liveSince,
  seriesId: seriesId,
);

/// Records calls; answers from settable handlers.
class FakeMeetingsRepository extends Fake implements MeetingsRepository {
  final List<(DateTime, DateTime)> rangeCalls = [];

  /// `(scope, projectId)` of each [listRange] call.
  final List<(MeetingScope, String?)> rangeFilters = [];
  List<MeetingListItem> rows = [];

  /// Drives an upload: the test pushes progress and completes it.
  Completer<Result<Attachment, AppFailure>>? pendingUpload;
  void Function(int sent, int total)? lastProgress;
  CancelToken? lastCancelToken;

  @override
  Future<Result<MeetingRange, AppFailure>> listRange({
    required DateTime from,
    required DateTime to,
    MeetingScope scope = MeetingScope.invited,
    String? projectId,
  }) async {
    rangeCalls.add((from, to));
    rangeFilters.add((scope, projectId));
    final inRange = rows
        .where((m) => !m.date.isBefore(from) && !m.date.isAfter(to))
        .toList();
    final counts = <DateTime, int>{};
    for (final m in inRange) {
      counts[m.date] = (counts[m.date] ?? 0) + 1;
    }
    return Ok(
      MeetingRange(
        meetings: inRange,
        days: [
          for (final e in counts.entries)
            MeetingDayCount(date: e.key, count: e.value),
        ],
      ),
    );
  }

  /// What [get] answers.
  Meeting? detail;

  @override
  Future<Result<Meeting, AppFailure>> get(String meetingId) async =>
      detail == null ? const Err(NotFoundFailure()) : Ok(detail!);

  /// Each [create]'s body; it answers [detail].
  final List<CreateMeetingRequest> creates = [];

  @override
  Future<Result<Meeting, AppFailure>> create(CreateMeetingRequest body) async {
    creates.add(body);
    final failure = writeFailure;
    if (failure != null) return Err(failure);
    return detail == null ? const Err(NotFoundFailure()) : Ok(detail!);
  }

  /// What the user lookups answer.
  List<UserRef> users = [];

  @override
  Future<Result<List<UserRef>, AppFailure>> usersByIds(
    List<String> ids,
  ) async => Ok(users.where((u) => ids.contains(u.id)).toList());

  @override
  Future<Result<List<UserRef>, AppFailure>> searchUsers(
    String query, {
    int limit = 20,
  }) async => Ok(
    users
        .where((u) => u.displayName.toLowerCase().contains(query.toLowerCase()))
        .toList(),
  );

  /// Each [update]: its body and how far it applies.
  final List<(UpdateMeetingRequest, MeetingApply)> updates = [];
  final List<(String, MeetingApply)> deletes = [];
  AppFailure? writeFailure;

  @override
  Future<Result<Meeting, AppFailure>> update(
    String meetingId, {
    required UpdateMeetingRequest body,
    required String etag,
    MeetingApply apply = MeetingApply.thisMeeting,
  }) async {
    updates.add((body, apply));
    final f = writeFailure;
    if (f != null) return Err(f);
    return detail == null ? const Err(NotFoundFailure()) : Ok(detail!);
  }

  @override
  Future<Result<Unit, AppFailure>> delete(
    String meetingId, {
    MeetingApply apply = MeetingApply.thisMeeting,
  }) async {
    deletes.add((meetingId, apply));
    final f = writeFailure;
    return f == null ? const Ok(Unit.instance) : Err(f);
  }

  @override
  bool get supportsLargeUploads => true;

  @override
  Future<Result<Attachment, AppFailure>> uploadArtifact(
    String meetingId, {
    required PickedUpload file,
    required ArtifactKind kind,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) {
    lastProgress = onProgress;
    lastCancelToken = cancelToken;
    final c = pendingUpload = Completer();
    unawaited(
      cancelToken?.whenCancel.then((_) {
        if (!c.isCompleted) {
          c.complete(
            const Err(NetworkFailure(cause: UploadCancelledException())),
          );
        }
      }),
    );
    return c.future;
  }
}

Attachment attachment(String id) => Attachment(
  id: id,
  projectId: 'p1',
  targetType: 'meeting',
  targetId: 'm1',
  filename: '$id.mp4',
  contentType: 'video/mp4',
  sizeBytes: 100,
  sha256: '',
  createdAt: DateTime(2026),
  kind: 'recording',
);
