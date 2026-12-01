import 'package:dio/dio.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/failure_mapper.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';

const _meetings = '/api/v1/meetings';

class CallRepositoryImpl implements CallRepository {
  CallRepositoryImpl(this._api);

  final ApiClient _api;

  String _call(String meetingId) => '$_meetings/$meetingId/call';

  /// Runs [call] and parses its body with [parse]; a body that does not
  /// parse is a failure rather than an exception escaping into a cubit.
  Future<Result<T, AppFailure>> _send<T>(
    Future<Response<dynamic>> Function() call,
    T Function(dynamic data) parse,
  ) async {
    try {
      final r = await call();
      return Ok(parse(r.data));
    } on DioException catch (e) {
      return Err(mapDioExceptionToFailure(e));
    } on Object catch (e) {
      return Err(UnknownFailure(cause: e));
    }
  }

  @override
  Future<Result<CallJoinInfo, AppFailure>> join(String meetingId) => _send(
    () => _api.dio.post<dynamic>('${_call(meetingId)}/join'),
    (d) => CallJoinInfo.fromJson(d as Map<String, dynamic>),
  );

  @override
  Future<Result<CallRoster, AppFailure>> roster(String meetingId) => _send(
    () => _api.dio.get<dynamic>(_call(meetingId)),
    (d) => CallRoster.fromJson(d as Map<String, dynamic>),
  );

  @override
  Future<Result<Unit, AppFailure>> moderate(
    String meetingId,
    CallModerationRequest request,
  ) => _send(
    () => _api.dio.post<dynamic>(
      '${_call(meetingId)}/moderate',
      data: request.toJson(),
    ),
    (_) => Unit.instance,
  );

  @override
  Future<Result<CallRecording?, AppFailure>> setRecording(
    String meetingId, {
    required bool start,
  }) => _send(
    () => _api.dio.post<dynamic>(
      '${_call(meetingId)}/recording',
      data: {'action': start ? 'start' : 'stop'},
    ),
    (d) => d is Map<String, dynamic> ? CallRecording.fromJson(d) : null,
  );

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(String meetingId) =>
      _send(
        () => _api.dio.get<dynamic>('${_call(meetingId)}/chat'),
        (d) =>
            ((d as Map<String, dynamic>)['messages'] as List<dynamic>? ??
                    const [])
                .map(
                  (e) => CallChatMessage.fromJson(e as Map<String, dynamic>),
                )
                .toList(),
      );

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String meetingId,
    String text,
  ) => _send(
    () => _api.dio.post<dynamic>(
      '${_call(meetingId)}/chat',
      data: {'text': text},
    ),
    (d) => CallChatMessage.fromJson(d as Map<String, dynamic>),
  );

  @override
  Future<Result<List<CallLobbyRequest>, AppFailure>> lobby(String meetingId) =>
      _send(
        () => _api.dio.get<dynamic>('${_call(meetingId)}/lobby'),
        (d) =>
            ((d as Map<String, dynamic>)['requests'] as List<dynamic>? ??
                    const [])
                .map(
                  (e) => CallLobbyRequest.fromJson(e as Map<String, dynamic>),
                )
                .toList(),
      );

  @override
  Future<Result<Unit, AppFailure>> decideLobby(
    String meetingId,
    String requestId, {
    required bool admit,
  }) => _send(
    () => _api.dio.post<dynamic>(
      '${_call(meetingId)}/lobby/$requestId',
      data: {'admit': admit},
    ),
    (_) => Unit.instance,
  );

  @override
  Future<Result<String, AppFailure>> regenerateGuestCode(String meetingId) =>
      _send(
        () => _api.dio.post<dynamic>('$_meetings/$meetingId/guest-code'),
        (d) => (d as Map<String, dynamic>)['guest_code'] as String,
      );
}
