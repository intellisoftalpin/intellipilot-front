import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/cubits/guest_join_cubit.dart';

import 'call_fakes.dart';

const _options = CallJoinOptions(cameraOn: true, cameraId: 'cam-1');

Ok<GuestJoinStatus, AppFailure> _status(
  GuestRequestStatus status, {
  bool withJoin = false,
}) => Ok(
  GuestJoinStatus(
    status: status,
    requestId: 'r1',
    meetingTitle: 'Standup',
    join: withJoin ? guestAdmission : null,
  ),
);

void main() {
  late FakeGuestRepository guests;

  setUp(() => guests = FakeGuestRepository());

  GuestJoinCubit make() => GuestJoinCubit(guests: guests, code: 'bcd-fghj-kmn');

  /// Loads, enters a name and asks to join.
  Future<GuestJoinCubit> requested() async {
    final c = make();
    await c.load();
    expect(c.submitName('  Ann  '), isTrue);
    await c.request(_options);
    return c;
  }

  group('name', () {
    test('cleaning follows the server: trimmed, 1–60, no controls', () {
      expect(cleanGuestName('  Ann \u0007 '), 'Ann');
      expect(cleanGuestName('   '), isNull);
      expect(cleanGuestName('x' * 60), 'x' * 60);
      expect(cleanGuestName('x' * 61), isNull);
    });

    test('an empty name does not move on', () async {
      final c = make();
      addTearDown(c.close);
      await c.load();
      expect(c.submitName('  '), isFalse);
      expect(c.state.stage, GuestStage.name);
    });
  });

  group('lookup', () {
    test('a known code shows the meeting', () async {
      final c = make();
      addTearDown(c.close);
      await c.load();
      expect(c.state.stage, GuestStage.name);
      expect(c.state.title, 'Standup');
    });

    test('an unknown code is an invalid link', () async {
      guests.info = Err(coded('invalid_code', 404));
      final c = make();
      addTearDown(c.close);
      await c.load();
      expect(c.state.stage, GuestStage.invalidLink);
    });

    test('calls off on the instance', () async {
      guests.info = Ok(guestInfo(callsEnabled: false));
      final c = make();
      addTearDown(c.close);
      await c.load();
      expect(c.state.stage, GuestStage.unavailable);
      expect(c.state.title, 'Standup');
    });

    test('a network failure can be retried', () async {
      guests.info = const Err(NetworkFailure());
      final c = make();
      addTearDown(c.close);
      await c.load();
      expect(c.state.stage, GuestStage.loadFailed);
      guests.info = Ok(guestInfo());
      await c.load();
      expect(c.state.stage, GuestStage.name);
    });
  });

  group('joining', () {
    test('direct: admitted at once with the chosen devices', () async {
      final c = await requested();
      addTearDown(c.close);
      expect(guests.joins, [('bcd-fghj-kmn', 'Ann')]);
      expect(c.state.stage, GuestStage.admitted);
      expect(c.state.admission?.token, 'guest-tok');
      expect(c.state.options.cameraId, 'cam-1');
      expect(guests.pollCount, 0);
    });

    test('lobby: waits, polls every 3 s, then is admitted', () {
      fakeAsync((async) {
        guests
          ..joinResult = FakeGuestRepository.waiting
          ..polls = [
            _status(GuestRequestStatus.waiting),
            _status(GuestRequestStatus.admitted, withJoin: true),
          ];
        late GuestJoinCubit c;
        unawaited(requested().then((v) => c = v));
        async.flushMicrotasks();
        expect(c.state.stage, GuestStage.waiting);
        async.elapse(const Duration(milliseconds: 2900));
        expect(guests.pollCount, 0);
        async.elapse(const Duration(milliseconds: 200));
        expect(guests.pollCount, 1);
        expect(c.state.stage, GuestStage.waiting);
        async.elapse(const Duration(seconds: 3));
        expect(guests.pollCount, 2);
        expect(c.state.stage, GuestStage.admitted);
        expect(c.state.admission?.identity, 'guest-1');
        // No more polling once in.
        async.elapse(const Duration(seconds: 30));
        expect(guests.pollCount, 2);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('lobby: a host declines', () {
      fakeAsync((async) {
        guests
          ..joinResult = FakeGuestRepository.waiting
          ..polls = [_status(GuestRequestStatus.rejected)];
        late GuestJoinCubit c;
        unawaited(requested().then((v) => c = v));
        async.elapse(const Duration(seconds: 3));
        expect(c.state.stage, GuestStage.rejected);
        async.elapse(const Duration(seconds: 30));
        expect(guests.pollCount, 1);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('lobby: a request that is gone has expired; trying again', () {
      fakeAsync((async) {
        guests
          ..joinResult = FakeGuestRepository.waiting
          ..polls = [Err(coded('not_found', 404))];
        late GuestJoinCubit c;
        unawaited(requested().then((v) => c = v));
        async.elapse(const Duration(seconds: 3));
        expect(c.state.stage, GuestStage.expired);
        c.tryAgain();
        expect(c.state.stage, GuestStage.prejoin);
        expect(c.state.name, 'Ann');
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('lobby: rate limits and network hiccups keep waiting', () {
      fakeAsync((async) {
        guests
          ..joinResult = FakeGuestRepository.waiting
          ..polls = [
            Err(coded('rate_limited', 429)),
            const Err(NetworkFailure()),
            _status(GuestRequestStatus.admitted, withJoin: true),
          ];
        late GuestJoinCubit c;
        unawaited(requested().then((v) => c = v));
        async.elapse(const Duration(seconds: 6));
        expect(guests.pollCount, 2);
        expect(c.state.stage, GuestStage.waiting);
        async.elapse(const Duration(seconds: 3));
        expect(c.state.stage, GuestStage.admitted);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('lobby: cancelling stops polling and ignores late answers', () {
      fakeAsync((async) {
        guests.joinResult = FakeGuestRepository.waiting;
        late GuestJoinCubit c;
        unawaited(requested().then((v) => c = v));
        async.elapse(const Duration(seconds: 3));
        expect(guests.pollCount, 1);
        c.cancel();
        expect(c.state.stage, GuestStage.prejoin);
        // The request is withdrawn so moderators stop seeing it.
        expect(guests.cancelled, ['r1']);
        async.elapse(const Duration(seconds: 30));
        expect(guests.pollCount, 1);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('429 on the request: back to the devices with the reason', () async {
      guests.joinResult = Err(coded('rate_limited', 429));
      final c = await requested();
      addTearDown(c.close);
      expect(c.state.stage, GuestStage.prejoin);
      expect(c.state.failure, isA<RateLimitedFailure>());
    });

    test('409: calls are off', () async {
      guests.joinResult = Err(coded('calls_disabled', 409));
      final c = await requested();
      addTearDown(c.close);
      expect(c.state.stage, GuestStage.unavailable);
    });

    test('422: back to the name', () async {
      guests.joinResult = Err(coded('invalid_name', 422));
      final c = await requested();
      addTearDown(c.close);
      expect(c.state.stage, GuestStage.name);
      expect(c.state.failure, isA<ValidationFailure>());
    });

    test('404: the code was replaced meanwhile', () async {
      guests.joinResult = Err(coded('invalid_code', 404));
      final c = await requested();
      addTearDown(c.close);
      expect(c.state.stage, GuestStage.invalidLink);
    });

    test('leaving the call, then rejoining asks again', () async {
      final c = await requested();
      addTearDown(c.close);
      c.leftCall();
      expect(c.state.stage, GuestStage.left);
      expect(c.state.admission, isNull);
      c.tryAgain();
      expect(c.state.stage, GuestStage.prejoin);
      await c.request(_options);
      expect(guests.joins, hasLength(2));
      expect(c.state.stage, GuestStage.admitted);
    });
  });
}
