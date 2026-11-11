import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/power/keep_awake_service.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.callback);
  final void Function(Timer) callback;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => 0;
}

class _Rig {
  _Rig({bool enabled = true, bool withSetter = true}) {
    service = KeepAwakeService(
      nativeSetter: withSetter
          ? (flags) {
              calls.add(flags);
              return 1;
            }
          : null,
      periodicTimer: (d, cb) {
        final t = _FakeTimer(cb);
        periodic = t;
        return t;
      },
      oneShotTimer: (d, cb) {
        final t = _FakeTimer((_) => cb());
        oneShots.add(t);
        return t;
      },
      clock: () => now,
      log: logs.add,
      loadEnabled: () async => enabled,
      saveEnabled: (v) async => saved = v,
    );
  }
  late final KeepAwakeService service;
  final calls = <int>[];
  final logs = <String>[];
  final oneShots = <_FakeTimer>[];
  _FakeTimer? periodic;
  DateTime now = DateTime(2026, 1, 1, 12);
  bool? saved;
  Future<void> ready() => Future<void>.delayed(Duration.zero);
  void tick() => periodic!.callback(periodic!);
}

const _on = KeepAwakeService.esContinuous | KeepAwakeService.esSystemRequired;
const _off = KeepAwakeService.esContinuous;

void main() {
  test('acquire asserts ES_CONTINUOUS | ES_SYSTEM_REQUIRED, never display', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    expect(r.calls, [_on]);
    expect(_on & 0x2, 0, reason: 'ES_DISPLAY_REQUIRED must not be set');
    expect(r.service.isHeld, isTrue);
  });

  test('refcount by reason: releasing one keeps awake, both releases', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    r.service.acquire('pairing');
    r.service.release('pairing');
    expect(r.service.isHeld, isTrue);
    expect(r.calls.where((c) => c == _off), isEmpty);
    r.service.release('api-server');
    expect(r.service.isHeld, isFalse);
    expect(r.calls.last, _off);
    expect(r.calls.where((c) => c == _off).length, 1);
    expect(r.periodic!.cancelled, isTrue);
  });

  test('re-asserts on every 30 s tick', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    expect(r.service.reassertInterval, const Duration(seconds: 30));
    r.now = r.now.add(const Duration(seconds: 30));
    r.tick();
    r.now = r.now.add(const Duration(seconds: 30));
    r.tick();
    expect(r.calls, [_on, _on, _on]);
  });

  test('setting off releases immediately and on re-acquires', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    r.service.setEnabled(false);
    expect(r.calls.last, _off);
    expect(r.service.isHeld, isFalse);
    r.service.acquire('pairing');
    expect(r.service.isHeld, isFalse, reason: 'disabled: stays released');
    r.service.setEnabled(true);
    expect(r.calls.last, _on);
    expect(r.service.isHeld, isTrue);
  });

  test('saved setting OFF is honoured on startup', () async {
    final r = _Rig(enabled: false);
    r.service.acquire('api-server'); // before the setting is loaded
    expect(r.calls, isEmpty);
    await r.ready();
    expect(r.calls, isEmpty);
    expect(r.service.isHeld, isFalse);
  });

  test('setEnabledPersisted saves the value', () async {
    final r = _Rig();
    await r.service.setEnabledPersisted(false);
    expect(r.saved, isFalse);
    expect(r.service.enabled, isFalse);
  });

  test('noop never calls native and never holds', () {
    final s = KeepAwakeService.noop();
    s.acquire('api-server');
    expect(s.isHeld, isFalse);
    s.release('api-server');
    final r = _Rig(withSetter: false);
    r.service.acquire('x');
    expect(r.service.isHeld, isFalse);
    expect(r.calls, isEmpty);
  });

  test('gap over 120 s between ticks is logged; normal ticks are not', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    r.now = r.now.add(const Duration(seconds: 30));
    r.tick();
    expect(r.logs.where((l) => l.contains('gap detected')), isEmpty);
    r.now = r.now.add(const Duration(minutes: 9));
    r.tick();
    expect(
        r.logs.where((l) =>
            l.contains('gap detected: 540s') &&
            l.contains('the system was likely asleep/suspended')),
        hasLength(1));
  });

  test('acquire/release are logged; acquireFor auto-releases on expiry', () async {
    final r = _Rig();
    await r.ready();
    r.service.acquire('api-server');
    r.service.acquireFor('pairing', const Duration(minutes: 5));
    expect(r.logs.any((l) => l.startsWith('acquire "api-server"')), isTrue);
    expect(r.service.reasons, {'api-server', 'pairing'});
    r.oneShots.last.callback(r.oneShots.last);
    expect(r.service.reasons, {'api-server'});
    expect(r.logs.any((l) => l.startsWith('release "pairing"')), isTrue);
    expect(r.service.isHeld, isTrue);
  });

  test('native failure (returns 0 / throws) is logged, not thrown', () async {
    var n = 0;
    final logs = <String>[];
    final s = KeepAwakeService(
      nativeSetter: (_) => (++n == 1) ? 0 : throw StateError('boom'),
      periodicTimer: (d, cb) => _FakeTimer(cb),
      log: logs.add,
      loadEnabled: () async => true,
      saveEnabled: (_) async {},
    );
    await Future<void>.delayed(Duration.zero);
    s.acquire('a');
    s.acquire('b');
    s.release('a');
    s.release('b');
    expect(logs.any((l) => l.contains('returned 0')), isTrue);
    expect(logs.any((l) => l.contains('boom')), isTrue);
  });
}