import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/network/api_config.dart';
import 'package:intellipilot/core/utils/uuid_gen.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/data/meetings_repository_impl.dart';

class _FixedUuid implements UuidGen {
  @override
  String v4() => 'fixed';
}

/// Records each request and answers with [reply].
class _Recorder implements HttpClientAdapter {
  _Recorder(this.reply);
  final Object Function(RequestOptions o) reply;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(reply(options)),
      200,
      headers: const {
        'content-type': ['application/json'],
      },
    );
  }
}

const _meeting = <String, dynamic>{
  'id': 'm1',
  'project_id': null,
  'host_id': 'u1',
  'title': 'T',
  'meeting_date': '2026-09-22',
  'created_at': '2026-01-01T00:00:00Z',
  'modified_at': '2026-01-01T00:00:00Z',
  'can_modify': true,
};

(MeetingsRepositoryImpl, _Recorder) _repo(
  Object Function(RequestOptions o) reply,
) {
  final rec = _Recorder(reply);
  final api = ApiClient(
    config: const ApiConfig(baseUrl: 'http://test'),
    uuidGen: _FixedUuid(),
    tokenProvider: () => null,
    dio: Dio()..httpClientAdapter = rec,
  );
  return (MeetingsRepositoryImpl(api, tokenProvider: () => null), rec);
}

void main() {
  test('listRange hits the global route with scope and project', () async {
    final (repo, rec) = _repo(
      (_) => {'meetings': <Object>[], 'days': <Object>[]},
    );
    await repo.listRange(
      from: DateTime(2026, 9),
      to: DateTime(2026, 9, 30),
      scope: MeetingScope.visible,
      projectId: kNoProjectFilter,
    );
    final r = rec.requests.single;
    expect(r.path, '/api/v1/meetings');
    expect(r.queryParameters, {
      'from': '2026-09-01',
      'to': '2026-09-30',
      'scope': 'visible',
      'project_id': 'none',
    });

    await repo.listRange(from: DateTime(2026, 9), to: DateTime(2026, 9, 30));
    expect(rec.requests.last.queryParameters, {
      'from': '2026-09-01',
      'to': '2026-09-30',
      'scope': 'invited',
    });
  });

  test('meeting CRUD and files use /api/v1/meetings/{id}', () async {
    final (repo, rec) = _repo(
      (o) => o.path.endsWith('/url')
          ? {'url': '/x', 'expires_at': 1, 'filename': 'f'}
          : _meeting,
    );
    final created = await repo.create(
      CreateMeetingRequest(title: 'T', date: DateTime(2026, 9, 22)),
    );
    expect(created.valueOrNull?.projectId, isNull);
    expect(rec.requests.last.method, 'POST');
    expect(rec.requests.last.path, '/api/v1/meetings');
    expect((rec.requests.last.data as Map)['project_id'], isNull);

    await repo.get('m1');
    expect(rec.requests.last.path, '/api/v1/meetings/m1');

    await repo.update(
      'm1',
      body: const UpdateMeetingRequest(setProject: true, projectId: 'p2'),
      etag: '"m1:1"',
    );
    expect(rec.requests.last.method, 'PATCH');
    expect(rec.requests.last.headers['If-Match'], '"m1:1"');
    expect(rec.requests.last.data, {'project_id': 'p2'});

    await repo.link('m1', MeetingLinkKind.participants, 'u2');
    expect(rec.requests.last.path, '/api/v1/meetings/m1/links/participants/u2');

    await repo.signUrl('m1', 'a1');
    expect(rec.requests.last.path, '/api/v1/meetings/m1/artifacts/a1/url');
  });

  test('series edits and deletes carry apply=following', () async {
    final (repo, rec) = _repo((o) => o.method == 'DELETE' ? '' : _meeting);
    await repo.update(
      'm1',
      body: const UpdateMeetingRequest(setRecurrence: true),
      etag: '"m1:1"',
      apply: MeetingApply.following,
    );
    expect(rec.requests.last.queryParameters, {'apply': 'following'});
    expect(rec.requests.last.data, {'recurrence': null});
    await repo.update(
      'm1',
      body: const UpdateMeetingRequest(title: 'x'),
      etag: '"m1:1"',
    );
    expect(rec.requests.last.queryParameters, isEmpty);
    await repo.delete('m1', apply: MeetingApply.following);
    expect(rec.requests.last.method, 'DELETE');
    expect(rec.requests.last.queryParameters, {'apply': 'following'});
    await repo.delete('m1');
    expect(rec.requests.last.queryParameters, isEmpty);
  });

  test('user lookup by text and by ids', () async {
    final (repo, rec) = _repo(
      (_) => {
        'users': [
          {'id': 'u2', 'username': 'bob', 'full_name': 'Bob B'},
        ],
      },
    );
    final found = await repo.searchUsers('bo');
    expect(found.valueOrNull?.single.displayName, 'Bob B');
    expect(rec.requests.last.path, '/api/v1/users/lookup');
    expect(rec.requests.last.queryParameters, {'q': 'bo', 'limit': '20'});

    await repo.usersByIds(['u2', 'u3']);
    expect(rec.requests.last.queryParameters, {'ids': 'u2,u3'});

    final before = rec.requests.length;
    expect((await repo.usersByIds(const [])).valueOrNull, isEmpty);
    expect(rec.requests, hasLength(before));
  });
}
