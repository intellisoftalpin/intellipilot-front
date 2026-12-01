// Underscore-prefixed fields are clearer than `{required this._repo}` in
// the public constructor — silence the lint at file scope.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/failure_mapper.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/io/file_picker.dart';
import 'package:intellipilot/core/io/large_upload.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/network/interceptors/auth_interceptor.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/activity/data/dtos/activity_dtos.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';

/// Project-scoped routes — still used for an issue's / epic's meetings.
const _projects = '/api/v1/projects';

/// Every meeting, with or without a project, lives here.
const _meetings = '/api/v1/meetings';
const _users = '/api/v1/users/lookup';

class MeetingsRepositoryImpl implements MeetingsRepository {
  MeetingsRepositoryImpl(
    this._api, {
    required AccessTokenProvider tokenProvider,
    LargeUploader? uploader,
  }) : _tokenProvider = tokenProvider,
       _uploader = uploader ?? LargeUploader();

  final ApiClient _api;
  final AccessTokenProvider _tokenProvider;
  final LargeUploader _uploader;

  String _meeting(String meetingId) => '$_meetings/$meetingId';

  Result<Meeting, AppFailure> _meetingOf(Response<dynamic> r) =>
      Ok(Meeting.fromJson(r.data as Map<String, dynamic>));

  Future<Result<Meeting, AppFailure>> _send(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      return _meetingOf(await call());
    } on DioException catch (e) {
      return Err(mapDioExceptionToFailure(e));
    }
  }

  Future<Result<Unit, AppFailure>> _sendUnit(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      await call();
      return const Ok<Unit, AppFailure>(Unit.instance);
    } on DioException catch (e) {
      if (e.response?.statusCode == 204) {
        return const Ok<Unit, AppFailure>(Unit.instance);
      }
      return Err(mapDioExceptionToFailure(e));
    }
  }

  @override
  Future<Result<MeetingRange, AppFailure>> listRange({
    required DateTime from,
    required DateTime to,
    MeetingScope scope = MeetingScope.invited,
    String? projectId,
  }) async {
    final res = await _api.get(
      _meetings,
      query: {
        'from': formatMeetingDate(from),
        'to': formatMeetingDate(to),
        'scope': scope.wire,
        'project_id': ?projectId,
      },
    );
    return res.when(
      ok: (r) => Ok(MeetingRange.fromJson(r.data as Map<String, dynamic>)),
      err: Err.new,
    );
  }

  @override
  Future<Result<Meeting, AppFailure>> get(String meetingId) =>
      _send(() => _api.dio.get<dynamic>(_meeting(meetingId)));

  @override
  Future<Result<Meeting, AppFailure>> create(CreateMeetingRequest body) =>
      _send(() => _api.dio.post<dynamic>(_meetings, data: body.toJson()));

  @override
  Future<Result<Meeting, AppFailure>> update(
    String meetingId, {
    required UpdateMeetingRequest body,
    required String etag,
    MeetingApply apply = MeetingApply.thisMeeting,
  }) => _send(
    () => _api.dio.patch<dynamic>(
      _meeting(meetingId),
      data: body.toJson(),
      queryParameters: _applyQuery(apply),
      options: Options(headers: {'If-Match': etag}),
    ),
  );

  /// `?apply=following` when asked; "this" is the server's default.
  static Map<String, dynamic>? _applyQuery(MeetingApply apply) =>
      apply == MeetingApply.following ? {'apply': apply.wire} : null;

  @override
  Future<Result<Unit, AppFailure>> delete(
    String meetingId, {
    MeetingApply apply = MeetingApply.thisMeeting,
  }) => _sendUnit(
    () => _api.dio.delete<dynamic>(
      _meeting(meetingId),
      queryParameters: _applyQuery(apply),
    ),
  );

  @override
  Future<Result<Meeting, AppFailure>> link(
    String meetingId,
    MeetingLinkKind kind,
    String targetId,
  ) => _send(
    () => _api.dio.post<dynamic>(
      '${_meeting(meetingId)}/links/${kind.wire}/$targetId',
    ),
  );

  @override
  Future<Result<Meeting, AppFailure>> unlink(
    String meetingId,
    MeetingLinkKind kind,
    String targetId,
  ) => _send(
    () => _api.dio.delete<dynamic>(
      '${_meeting(meetingId)}/links/${kind.wire}/$targetId',
    ),
  );

  @override
  bool get supportsLargeUploads => _uploader.isSupported;

  @override
  Future<PickedUpload?> pickUpload({String? accept}) =>
      _uploader.pick(accept: accept);

  @override
  Future<Result<Attachment, AppFailure>> uploadArtifact(
    String meetingId, {
    required PickedUpload file,
    required ArtifactKind kind,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    // A cheap authenticated read first: it goes through Dio, so an expired
    // access token is refreshed here. The upload itself bypasses Dio (see
    // [LargeUploader]) and would otherwise fail a long transfer on a 401.
    final probe = await get(meetingId);
    final probeFailure = probe.failureOrNull;
    if (probeFailure != null) return Err(probeFailure);

    final token = _tokenProvider();
    final url =
        '${_api.baseUrl}${_meeting(meetingId)}'
        '/artifacts?kind=${kind.wire}';
    try {
      final res = await _uploader.send(
        url: url,
        file: file,
        headers: {
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
        withCredentials: _api.config.withCredentials,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      if (res.ok) {
        return Ok(
          Attachment.fromJson(jsonDecode(res.body) as Map<String, dynamic>),
        );
      }
      return Err(failureFromResponse(res.status, res.body));
    } on UploadCancelledException catch (e) {
      return Err(NetworkFailure(cause: e));
    } on Object catch (e) {
      return Err(NetworkFailure(cause: e));
    }
  }

  @override
  Future<Result<Unit, AppFailure>> deleteArtifact(
    String meetingId,
    String attachmentId,
  ) => _sendUnit(
    () => _api.dio.delete<dynamic>(
      '${_meeting(meetingId)}/artifacts/$attachmentId',
    ),
  );

  @override
  Future<Result<Meeting, AppFailure>> importText(
    String meetingId, {
    required MeetingTextTarget target,
    required PickedFile file,
  }) => _send(
    () => _api.dio.post<dynamic>(
      '${_meeting(meetingId)}/${target.wire}/import',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(file.bytes, filename: file.name),
      }),
      options: Options(contentType: 'multipart/form-data'),
    ),
  );

  @override
  Future<Result<SignedDownload, AppFailure>> signUrl(
    String meetingId,
    String attachmentId,
  ) async {
    final res = await _api.get(
      '${_meeting(meetingId)}/artifacts/$attachmentId/url',
    );
    return res.when(
      ok: (r) => Ok(SignedDownload.fromJson(r.data as Map<String, dynamic>)),
      err: Err.new,
    );
  }

  Future<Result<List<MeetingListItem>, AppFailure>> _linked(String path) async {
    final res = await _api.get(path);
    return res.when(
      ok: (r) {
        final raw =
            (r.data as Map<String, dynamic>)['meetings'] as List<dynamic>? ??
            const [];
        return Ok(
          raw
              .map((e) => MeetingListItem.fromJson(e as Map<String, dynamic>))
              .toList(),
        );
      },
      err: Err.new,
    );
  }

  @override
  Future<Result<List<MeetingListItem>, AppFailure>> forIssue(
    String projectId,
    String issueId,
  ) => _linked('$_projects/$projectId/issues/$issueId/meetings');

  @override
  Future<Result<List<MeetingListItem>, AppFailure>> forEpic(
    String projectId,
    String epicId,
  ) => _linked('$_projects/$projectId/epics/$epicId/meetings');

  Future<Result<List<UserRef>, AppFailure>> _lookup(
    Map<String, dynamic> query,
  ) async {
    final res = await _api.get(_users, query: query);
    return res.when(
      ok: (r) {
        final raw =
            (r.data as Map<String, dynamic>)['users'] as List<dynamic>? ??
            const [];
        return Ok(
          raw.map((e) => UserRef.fromJson(e as Map<String, dynamic>)).toList(),
        );
      },
      err: Err.new,
    );
  }

  @override
  Future<Result<List<UserRef>, AppFailure>> searchUsers(
    String query, {
    int limit = 20,
  }) => _lookup({'q': query, 'limit': '$limit'});

  @override
  Future<Result<List<UserRef>, AppFailure>> usersByIds(List<String> ids) {
    if (ids.isEmpty) return Future.value(const Ok([]));
    return _lookup({'ids': ids.join(',')});
  }
}

/// Classify a raw HTTP answer the way [mapDioExceptionToFailure] classifies a
/// Dio one, for requests that do not go through Dio.
AppFailure failureFromResponse(int status, String body) {
  Problem? problem;
  try {
    final json = jsonDecode(body);
    if (json is Map<String, dynamic>) problem = Problem.fromJson(json);
  } on FormatException {
    problem = null;
  }
  problem ??= Problem.fallback(status: status);
  return switch (status) {
    401 => UnauthorizedFailure(problem: problem),
    403 => ForbiddenFailure(problem: problem),
    404 => NotFoundFailure(problem: problem),
    409 || 412 => ConflictFailure(problem: problem),
    422 => ValidationFailure(fieldErrors: problem.errors, problem: problem),
    429 => RateLimitedFailure(retryAfter: problem.retryAfter, problem: problem),
    >= 500 => ServerFailure(problem: problem),
    _ => UnknownFailure(problem: problem),
  };
}
