import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

import 'app_notification.dart';

/// The phone's own notification center. Nothing here is pushed: every entry is
/// derived on the phone from what a refresh brought (signed snapshots, the
/// cloud's clock) or from the outcome of a command this phone sent. Only the
/// last [maxItems] entries and their «read» flags are kept, in the same secret
/// store as the rest of the app's state, and [wipe] removes all of it.
class NotificationCenter extends ChangeNotifier {
  NotificationCenter(this._secrets, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SecretStore _secrets;
  final DateTime Function() _now;

  static const storageKey = 'admin.notifications';
  static const maxItems = 100;
  static const _maxSeen = 500;

  /// The office counts as offline when the cloud's own clock is this far
  /// past the office's last contact (both from the cloud: the phone clock is
  /// never part of the comparison).
  static const offlineAfter = Duration(minutes: 30);

  /// Same threshold as the dashboard's «بيانات قديمة».
  static const staleAfter = Duration(minutes: 15);

  List<AppNotification> _items = const [];
  final Set<String> _seenApprovals = {};
  final Set<String> _seenCommands = {};
  final Set<String> _active = {};
  bool _baselined = false;
  bool _loaded = false;
  Future<void> _chain = Future<void>.value();

  /// Newest first.
  List<AppNotification> get items => List.unmodifiable(_items);
  int get unread => _items.where((n) => !n.read).length;

  Future<void> load() => _serial(_load);

  Future<void> _load() async {
    if (_loaded) return;
    final raw = await _secrets.read(storageKey);
    _loaded = true;
    if (raw == null) return;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      _items = [
        for (final entry in (data['items'] as List? ?? const []))
          ?AppNotification.tryParse(entry),
      ].take(maxItems).toList();
      _seenApprovals
        ..clear()
        ..addAll((data['seen'] as List? ?? const []).whereType<String>());
      _seenCommands
        ..clear()
        ..addAll((data['cmds'] as List? ?? const []).whereType<String>());
      _active
        ..clear()
        ..addAll((data['active'] as List? ?? const []).whereType<String>());
      _baselined = data['baselined'] == true;
    } on FormatException {
      // a damaged record starts the center empty
    }
    notifyListeners();
  }

  Future<void> _save() => _secrets.write(
    storageKey,
    jsonEncode({
      'v': 1,
      'items': [for (final n in _items) n.toJson()],
      'seen': _seenApprovals.toList(),
      'cmds': _seenCommands.toList(),
      'active': _active.toList(),
      'baselined': _baselined,
    }),
  );

  Future<void> _serial(Future<void> Function() step) {
    final next = _chain.then((_) => step());
    _chain = next.catchError((Object _) {});
    return next;
  }

  /// Derives the notifications of one refresh. A new approval item raises one
  /// notification, once: the keys already seen are remembered, so reading the
  /// same list again adds nothing. The first list ever read only sets the
  /// baseline (it is what the phone already had, not news).
  Future<void> observe(VerifiedSnapshots snapshots) => _serial(() async {
    await _load();
    final fresh = <AppNotification>[];
    final serverNow = snapshots.serverTime;
    final stamp = serverNow ?? _now();

    final current = <String, AppNotification>{};
    for (final kind in SnapshotKinds.approvals) {
      for (final item in snapshots.items.where((i) => i.kind == kind)) {
        final payload = item.payload;
        final list = payload is Map ? payload['items'] : null;
        if (list is! List) continue;
        for (final entry in list.whereType<Map>()) {
          final ref = '${entry['ref'] ?? entry['id'] ?? entry['summary'] ?? ''}';
          if (ref.isEmpty) continue;
          final key = '$kind|$ref';
          current[key] ??= AppNotification(
            id: 'approval:$key',
            kind: NotificationKind.approval,
            at: stamp,
            sub: kind,
            arg: [ref, '${entry['summary'] ?? ''}'].where((s) => s.isNotEmpty).toSet().join(' · '),
          );
        }
      }
    }
    if (_baselined) {
      for (final entry in current.entries) {
        if (!_seenApprovals.contains(entry.key)) fresh.add(entry.value);
      }
    }
    _seenApprovals.addAll(current.keys);
    while (_seenApprovals.length > _maxSeen) {
      _seenApprovals.remove(_seenApprovals.first);
    }
    _baselined = true;

    // Conditions raise one notification when they begin, not on every refresh.
    final active = <String>{};
    final seenAt = snapshots.desktopLastSeenAt;
    if (serverNow != null && seenAt != null) {
      final gap = serverNow.difference(seenAt);
      if (gap >= offlineAfter) {
        active.add('offline');
        if (!_active.contains('offline')) {
          fresh.add(
            AppNotification(
              id: 'offline:${stamp.millisecondsSinceEpoch}',
              kind: NotificationKind.officeOffline,
              at: stamp,
              minutes: gap.inMinutes,
            ),
          );
        }
      }
    }
    if (snapshots.items.isNotEmpty) {
      final newest = snapshots.items
          .map((i) => i.asOf)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      if (stamp.isAfter(newest.add(staleAfter))) {
        active.add('stale');
        if (!_active.contains('stale')) {
          fresh.add(
            AppNotification(
              id: 'stale:${stamp.millisecondsSinceEpoch}',
              kind: NotificationKind.staleData,
              at: stamp,
              minutes: stamp.difference(newest).inMinutes,
            ),
          );
        }
      }
    }
    if (snapshots.rejected > 0) {
      active.add('unverified');
      if (!_active.contains('unverified')) {
        fresh.add(
          AppNotification(
            id: 'unverified:${stamp.millisecondsSinceEpoch}',
            kind: NotificationKind.unverified,
            at: stamp,
          ),
        );
      }
    }
    _active
      ..clear()
      ..addAll(active);
    await _add(fresh);
  });

  /// The final state of a command this phone sent (`done`, `rejected` or
  /// `expired`). It comes from the status read after sending, or later from
  /// the cloud's command log; [commandId] makes a repeated answer count once.
  Future<void> recordCommandEvent({
    required String commandId,
    required String status,
    String? reason,
  }) => _serial(() async {
    await _load();
    await _add(
      _commandEvents([(id: commandId, status: status, reason: reason)], _now()),
    );
  });

  /// Commands newer than this are announced when the log shows them final.
  static const commandWindow = Duration(days: 8);

  /// «نُفِّذ أمرك» / «رُفض: السبب» from the cloud's command log. Each command
  /// raises one notification, keyed by its id and final state, however many
  /// times the log is read; a command older than [commandWindow] is history,
  /// not news, and a cancelled one (the user did it) raises nothing.
  Future<void> observeCommands(
    List<CommandHistoryEntry> entries, {
    DateTime? now,
  }) => _serial(() async {
    await _load();
    final at = now ?? _now();
    await _add(
      _commandEvents([
        for (final e in entries)
          if (at.difference(e.createdAt) <= commandWindow &&
              !(e.status == RemoteStatus.expired && e.reason == 'cancelled'))
            (id: e.id, status: e.status.name, reason: e.reason),
      ], at),
    );
  });

  List<AppNotification> _commandEvents(
    List<({String id, String status, String? reason})> events,
    DateTime at,
  ) {
    final out = <AppNotification>[];
    for (final e in events) {
      final kind = switch (e.status) {
        'done' => NotificationKind.commandDone,
        'rejected' => NotificationKind.commandRejected,
        'expired' => NotificationKind.commandExpired,
        _ => null,
      };
      if (kind == null || !_seenCommands.add('${e.id}|${e.status}')) continue;
      final reason = e.reason;
      out.add(
        AppNotification(
          id: 'cmd:${e.id}',
          kind: kind,
          at: at,
          arg: reason == null || reason.isEmpty ? null : reason,
        ),
      );
    }
    while (_seenCommands.length > _maxSeen) {
      _seenCommands.remove(_seenCommands.first);
    }
    return out;
  }

  Future<void> _add(List<AppNotification> fresh) async {
    final known = {for (final n in _items) n.id};
    final added = [
      for (final n in fresh)
        if (known.add(n.id)) n,
    ];
    final changed = added.isNotEmpty;
    if (changed) {
      _items = [...added.reversed, ..._items].take(maxItems).toList();
    }
    await _save();
    if (changed) notifyListeners();
  }

  Future<void> markAllRead() => _serial(() async {
    await _load();
    if (unread == 0) return;
    _items = [for (final n in _items) n.asRead()];
    await _save();
    notifyListeners();
  });

  Future<void> markRead(String id) => _serial(() async {
    await _load();
    if (!_items.any((n) => n.id == id && !n.read)) return;
    _items = [for (final n in _items) n.id == id ? n.asRead() : n];
    await _save();
    notifyListeners();
  });

  /// Forgets every notification, the seen list and the stored copy: part of
  /// the wipe of a phone.
  Future<void> wipe() => _serial(() async {
    _items = const [];
    _seenApprovals.clear();
    _seenCommands.clear();
    _active.clear();
    _baselined = false;
    _loaded = false;
    await _secrets.delete(storageKey);
    notifyListeners();
  });
}
