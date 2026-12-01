import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/network/api_config.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/core/utils/uuid_gen.dart';
import 'package:intellipilot/features/admin/data/admin_repository_impl.dart';
import 'package:intellipilot/features/admin/data/dtos/call_settings_dtos.dart';
import 'package:intellipilot/features/admin/domain/admin_repository.dart';
import 'package:intellipilot/features/admin/presentation/admin_calls_page.dart';
import 'package:intellipilot/features/admin/presentation/cubits/admin_calls_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

const _settingsJson = {
  'enabled': true,
  'server_url': 'wss://lk.example.com',
  'api_url': 'http://livekit:7880',
  'api_key': 'APIkey',
  'api_secret_set': true,
  'usable': true,
  'recording_enabled': true,
  'recording_folder_configured': false,
  'updated_at': '2026-11-30T10:00:00Z',
};

CallSettings _settings({bool secretSet = true, bool folder = true}) =>
    CallSettings(
      enabled: true,
      serverUrl: 'wss://lk.example.com',
      apiUrl: '',
      apiKey: 'APIkey',
      apiSecretSet: secretSet,
      usable: secretSet,
      recordingFolderConfigured: folder,
      updatedAt: DateTime.utc(2026, 11, 30),
    );

class _FakeAdmin extends Fake implements AdminRepository {
  CallSettings settings = _settings();
  final List<UpdateCallSettingsRequest> saved = [];
  final List<UpdateCallSettingsRequest> tested = [];
  AppFailure? saveFailure;

  @override
  Future<Result<CallSettings, AppFailure>> getCallSettings() async =>
      Ok(settings);

  @override
  Future<Result<CallSettings, AppFailure>> updateCallSettings(
    UpdateCallSettingsRequest req,
  ) async {
    saved.add(req);
    final f = saveFailure;
    if (f != null) return Err(f);
    settings = CallSettings(
      enabled: req.enabled,
      serverUrl: req.serverUrl,
      apiUrl: req.apiUrl,
      apiKey: req.apiKey,
      apiSecretSet: true,
      usable: true,
      updatedAt: DateTime.utc(2026, 12),
    );
    return Ok(settings);
  }

  @override
  Future<Result<CallSettingsTestResult, AppFailure>> testCallSettings(
    UpdateCallSettingsRequest req,
  ) async {
    tested.add(req);
    return const Ok(CallSettingsTestResult(ok: false, error: 'bad key'));
  }
}

void main() {
  group('call settings DTOs and repository', () {
    test('a blank secret is left out so the stored one stays', () {
      const req = UpdateCallSettingsRequest(
        enabled: true,
        serverUrl: 'wss://x',
        apiUrl: '',
        apiKey: 'k',
        apiSecret: '',
      );
      expect(req.toJson().containsKey('api_secret'), isFalse);
      expect(req.toJson()['recording_enabled'], isFalse);
      expect(req.toTestJson().containsKey('enabled'), isFalse);
      const withSecret = UpdateCallSettingsRequest(
        enabled: false,
        serverUrl: 'wss://x',
        apiUrl: 'http://livekit:7880',
        apiKey: 'k',
        apiSecret: 's',
      );
      expect(withSecret.toJson(), {
        'enabled': false,
        'recording_enabled': false,
        'server_url': 'wss://x',
        'api_url': 'http://livekit:7880',
        'api_key': 'k',
        'api_secret': 's',
      });
    });

    test('get, put and test hit /admin/calls', () async {
      final adapter = _Adapter((o) {
        if (o.path.endsWith('/test')) {
          return _json({'ok': false, 'error': 'unauthorized'});
        }
        return _json(_settingsJson);
      });
      final repo = AdminRepositoryImpl(
        ApiClient(
          config: const ApiConfig(baseUrl: 'http://localhost'),
          uuidGen: const DefaultUuidGen(),
          tokenProvider: () => null,
          dio: Dio()..httpClientAdapter = adapter,
        ),
      );
      final got = (await repo.getCallSettings()).valueOrNull;
      expect(got?.apiSecretSet, isTrue);
      expect(got?.apiUrl, 'http://livekit:7880');
      expect(got?.recordingEnabled, isTrue);
      expect(got?.recordingFolderConfigured, isFalse);
      const req = UpdateCallSettingsRequest(
        enabled: true,
        serverUrl: 'wss://lk.example.com',
        apiUrl: '',
        apiKey: 'APIkey',
      );
      expect((await repo.updateCallSettings(req)).valueOrNull?.usable, isTrue);
      final t = (await repo.testCallSettings(req)).valueOrNull;
      expect(t?.ok, isFalse);
      expect(t?.error, 'unauthorized');
      expect(adapter.requests.map((r) => '${r.method} ${r.path}'), [
        'GET /api/v1/admin/calls',
        'PUT /api/v1/admin/calls',
        'POST /api/v1/admin/calls/test',
      ]);
    });

    test('validation errors come back as such', () async {
      final repo = AdminRepositoryImpl(
        ApiClient(
          config: const ApiConfig(baseUrl: 'http://localhost'),
          uuidGen: const DefaultUuidGen(),
          tokenProvider: () => null,
          dio: Dio()
            ..httpClientAdapter = _Adapter(
              (_) => _json({
                'type': 'https://intellipilot.dev/problems/validation_failed',
                'title': 'Invalid',
                'status': 422,
              }, status: 422),
            ),
        ),
      );
      final f = (await repo.updateCallSettings(
        const UpdateCallSettingsRequest(
          enabled: true,
          serverUrl: 'nope',
          apiUrl: '',
          apiKey: '',
        ),
      )).failureOrNull;
      expect(f, isA<ValidationFailure>());
    });
  });

  group('AdminCallsCubit', () {
    test('loads, saves and keeps the form on failure', () async {
      final repo = _FakeAdmin();
      final cubit = AdminCallsCubit(repo);
      addTearDown(cubit.close);
      await cubit.load();
      expect(cubit.state, isA<AdminCallsLoaded>());
      const req = UpdateCallSettingsRequest(
        enabled: false,
        serverUrl: 'wss://new',
        apiUrl: '',
        apiKey: 'k',
      );
      expect(await cubit.save(req), isNull);
      expect(
        (cubit.state as AdminCallsLoaded).settings.serverUrl,
        'wss://new',
      );
      repo.saveFailure = const ValidationFailure(fieldErrors: []);
      expect(await cubit.save(req), isA<ValidationFailure>());
      expect((cubit.state as AdminCallsLoaded).saving, isFalse);
    });
  });

  group('AdminCallsView', () {
    Future<_FakeAdmin> pump(
      WidgetTester tester, {
      bool secretSet = true,
      bool folder = true,
    }) async {
      tester.view
        ..physicalSize = const Size(1000, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeAdmin()
        ..settings = _settings(secretSet: secretSet, folder: folder);
      final cubit = AdminCallsCubit(repo);
      addTearDown(cubit.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<AdminCallsCubit>.value(
            value: cubit,
            child: const AdminCallsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('shows the stored secret as set, never its value', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const Key('admin-calls-secret-set')), findsOneWidget);
      final secret = tester.widget<TextField>(
        find.byKey(const Key('admin-calls-api-secret')),
      );
      expect(secret.controller?.text, isEmpty);
      expect(secret.obscureText, isTrue);
      expect(find.text('http://livekit:7880'), findsOneWidget);
    });

    testWidgets('no secret yet: no indicator', (tester) async {
      await pump(tester, secretSet: false);
      expect(find.byKey(const Key('admin-calls-secret-set')), findsNothing);
    });

    testWidgets('save sends the form; a blank secret is kept', (tester) async {
      final repo = await pump(tester);
      await tester.enterText(
        find.byKey(const Key('admin-calls-api-url')),
        'http://livekit:7880',
      );
      await tester.tap(find.byKey(const Key('admin-calls-save')));
      await tester.pumpAndSettle();
      expect(repo.saved.single.apiUrl, 'http://livekit:7880');
      expect(repo.saved.single.apiSecret, isNull);
      expect(find.text('Call settings saved'), findsOneWidget);
    });

    testWidgets('the recording switch is saved', (tester) async {
      final repo = await pump(tester);
      expect(
        find.byKey(const Key('admin-calls-recording-no-folder')),
        findsNothing,
      );
      expect(find.textContaining('Needs LiveKit Egress'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('admin-calls-recording')),
      );
      await tester.tap(find.byKey(const Key('admin-calls-recording')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-calls-save')));
      await tester.pumpAndSettle();
      expect(repo.saved.single.recordingEnabled, isTrue);
      expect(repo.saved.single.toJson()['recording_enabled'], isTrue);
    });

    testWidgets('no recordings folder: a warning', (tester) async {
      await pump(tester, folder: false);
      expect(
        find.byKey(const Key('admin-calls-recording-no-folder')),
        findsOneWidget,
      );
      expect(
        find.textContaining('INTELLIPILOT_RECORDINGS_DIR'),
        findsOneWidget,
      );
    });

    testWidgets('test connection reports the server answer', (tester) async {
      final repo = await pump(tester);
      await tester.enterText(
        find.byKey(const Key('admin-calls-api-secret')),
        'new-secret',
      );
      await tester.tap(find.byKey(const Key('admin-calls-test')));
      await tester.pumpAndSettle();
      expect(repo.tested.single.apiSecret, 'new-secret');
      expect(find.text('Connection failed'), findsOneWidget);
      expect(find.text('bad key'), findsOneWidget);
    });
  });
}
