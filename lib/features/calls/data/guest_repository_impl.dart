import 'package:dio/dio.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/failure_mapper.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';

const _guest = '/api/v1/guest';

class GuestRepositoryImpl implements GuestRepository {
  GuestRepositoryImpl(this._api);

  final ApiClient _api;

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
  Future<Result<GuestMeetingInfo, AppFailure>> meeting(String code) => _send(
    () => _api.dio.get<dynamic>(
      '$_guest/meetings/${Uri.encodeComponent(code.trim())}',
    ),
    (d) => GuestMeetingInfo.fromJson(d as Map<String, dynamic>),
  );

  @override
  Future<Result<GuestJoinStatus, AppFailure>> join(String code, String name) =>
      _send(
        () => _api.dio.post<dynamic>(
          '$_guest/join',
          data: {'code': code.trim(), 'name': name},
        ),
        (d) => GuestJoinStatus.fromJson(d as Map<String, dynamic>),
      );

  @override
  Future<Result<GuestJoinStatus, AppFailure>> poll(String requestId) => _send(
    () => _api.dio.get<dynamic>('$_guest/requests/$requestId'),
    (d) => GuestJoinStatus.fromJson(d as Map<String, dynamic>),
  );

  @override
  Future<Result<Unit, AppFailure>> cancel(String requestId) => _send(
    () => _api.dio.delete<dynamic>('$_guest/requests/$requestId'),
    (_) => Unit.instance,
  );

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(String guestToken) =>
      _send(
        () => _api.dio.get<dynamic>(
          '$_guest/chat',
          queryParameters: {'guest_token': guestToken},
        ),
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
    String guestToken,
    String text,
  ) => _send(
    () => _api.dio.post<dynamic>(
      '$_guest/chat',
      queryParameters: {'guest_token': guestToken},
      data: {'text': text},
    ),
    (d) => CallChatMessage.fromJson(d as Map<String, dynamic>),
  );
}
