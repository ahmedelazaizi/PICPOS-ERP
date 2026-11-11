import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/diagnostic_logger.dart';
import 'keep_awake_native_stub.dart'
    if (dart.library.ffi) 'keep_awake_native_io.dart';

export 'keep_awake_native_stub.dart'
    if (dart.library.ffi) 'keep_awake_native_io.dart'
    show ExecutionStateSetter;

/// Keeps Windows from sleeping while the PicPos LAN/API server is serving
/// phones, via `SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED)`.
///
/// * The display is NOT kept on (no `ES_DISPLAY_REQUIRED`).
/// * The call is per-thread, so it must run on the long-lived UI isolate
///   thread; it is re-asserted every [reassertInterval] for robustness.
/// * Holders are tracked by reason (e.g. `api-server`, `pairing`); the system
///   is released only when no reason is left or the setting is turned off.
/// * Two ticks more than [gapThreshold] apart are logged as a probable
///   sleep/suspend — this confirms the owner's symptom in the field logs.
class KeepAwakeService {
  KeepAwakeService({
    ExecutionStateSetter? nativeSetter,
    Timer Function(Duration, void Function(Timer))? periodicTimer,
    Timer Function(Duration, void Function())? oneShotTimer,
    DateTime Function()? clock,
    void Function(String message)? log,
    Future<bool> Function()? loadEnabled,
    Future<void> Function(bool value)? saveEnabled,
    this.reassertInterval = const Duration(seconds: 30),
    this.gapThreshold = const Duration(seconds: 120),
  })  : _setter = nativeSetter ?? createNativeExecutionStateSetter(),
        _periodicTimer = periodicTimer ?? Timer.periodic,
        _oneShotTimer = oneShotTimer ?? Timer.new,
        _clock = clock ?? DateTime.now,
        _log = log ?? _defaultLog,
        _loadEnabled = loadEnabled ?? _prefsLoad,
        _saveEnabled = saveEnabled ?? _prefsSave {
    _loaded = _setter == null; // nothing to apply without a native setter
    if (!_loaded) unawaited(_loadSetting());
  }

  /// Does nothing: for non-Windows platforms, web and tests.
  KeepAwakeService.noop()
      : _setter = null,
        _periodicTimer = Timer.periodic,
        _oneShotTimer = Timer.new,
        _clock = DateTime.now,
        _log = _defaultLog,
        _loadEnabled = _prefsLoad,
        _saveEnabled = _prefsSave,
        reassertInterval = const Duration(seconds: 30),
        gapThreshold = const Duration(seconds: 120),
        _loaded = true;

  static const String settingKey = 'keep_awake_while_serving';
  static const int esContinuous = 0x80000000;
  static const int esSystemRequired = 0x00000001;

  /// Process-wide instance (no-op automatically off Windows).
  static KeepAwakeService instance = KeepAwakeService();

  final Duration reassertInterval;
  final Duration gapThreshold;

  final ExecutionStateSetter? _setter;
  final Timer Function(Duration, void Function(Timer)) _periodicTimer;
  final Timer Function(Duration, void Function()) _oneShotTimer;
  final DateTime Function() _clock;
  final void Function(String) _log;
  final Future<bool> Function() _loadEnabled;
  final Future<void> Function(bool) _saveEnabled;

  final Set<String> _reasons = <String>{};
  final Map<String, Timer> _expiry = <String, Timer>{};
  bool _enabled = true;
  bool _loaded = false;
  bool _userSet = false; // an explicit setEnabled beats the async load
  bool _held = false;
  Timer? _ticker;
  DateTime? _lastTick;

  bool get enabled => _enabled;

  /// True while the native "system required" state is asserted.
  bool get isHeld => _held;

  Set<String> get reasons => Set.unmodifiable(_reasons);

  /// Registers [reason] as needing the system awake.
  void acquire(String reason) {
    final added = _reasons.add(reason);
    if (added) _emit('acquire "$reason" (holders: ${_reasons.join(', ')})');
    _apply();
  }

  /// Like [acquire] but auto-releases after [ttl] (e.g. a pairing code).
  void acquireFor(String reason, Duration ttl) {
    _expiry.remove(reason)?.cancel();
    acquire(reason);
    _expiry[reason] = _oneShotTimer(ttl, () {
      _expiry.remove(reason);
      release(reason);
    });
  }

  void release(String reason) {
    _expiry.remove(reason)?.cancel();
    final removed = _reasons.remove(reason);
    if (removed) {
      _emit('release "$reason" (holders: ${_reasons.isEmpty ? 'none' : _reasons.join(', ')})');
    }
    _apply();
  }

  /// Turns the feature on/off (without persisting). Off releases immediately.
  void setEnabled(bool value) {
    _enabled = value;
    _userSet = true;
    _emit('setting keep_awake_while_serving=${value ? 'on' : 'off'}');
    _apply();
  }

  /// Persists the setting and applies it.
  Future<void> setEnabledPersisted(bool value) async {
    setEnabled(value);
    await _saveEnabled(value);
  }

  /// Reads the saved setting (default ON) and applies it.
  Future<void> reloadSetting() => _loadSetting();

  Future<void> _loadSetting() async {
    try {
      final saved = await _loadEnabled();
      if (!_userSet) _enabled = saved;
    } catch (_) {
      // keep the default (ON)
    }
    _loaded = true;
    _apply();
  }

  void _apply() {
    if (!_loaded) return; // applied once the saved setting is known
    final shouldHold = _setter != null && _enabled && _reasons.isNotEmpty;
    if (shouldHold) {
      _assert();
      _held = true;
      _ticker ??= _startTicker();
    } else if (_held || _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
      _lastTick = null;
      if (_held) _call(esContinuous);
      _held = false;
    }
  }

  Timer _startTicker() {
    _lastTick = _clock();
    return _periodicTimer(reassertInterval, (_) => _onTick());
  }

  void _onTick() {
    final now = _clock();
    final last = _lastTick;
    if (last != null && now.difference(last) > gapThreshold) {
      _emit('gap detected: ${now.difference(last).inSeconds}s — '
          'the system was likely asleep/suspended');
    }
    _lastTick = now;
    _assert();
  }

  void _emit(String message) {
    if (_setter != null) _log(message); // silent no-op off Windows
  }

  void _assert() => _call(esContinuous | esSystemRequired);

  void _call(int flags) {
    final setter = _setter;
    if (setter == null) return;
    try {
      final previous = setter(flags);
      if (previous == 0) _emit('SetThreadExecutionState returned 0 (failed)');
    } catch (e) {
      _emit('SetThreadExecutionState error: $e');
    }
  }

  /// Cancels timers and releases the native state (app shutdown / tests).
  void dispose() {
    for (final t in _expiry.values) {
      t.cancel();
    }
    _expiry.clear();
    _reasons.clear();
    _apply();
  }

  static void _defaultLog(String message) {
    unawaited(DiagnosticLogger.log('KeepAwake', message));
  }

  static Future<bool> _prefsLoad() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(settingKey) ?? true;
  }

  static Future<void> _prefsSave(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(settingKey, value);
  }
}
