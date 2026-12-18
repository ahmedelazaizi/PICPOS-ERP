import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../admin_session.dart';

/// A signed command this phone holds that the cloud's log does not show yet.
class LocalPendingCommand {
  const LocalPendingCommand({
    required this.id,
    required this.type,
    required this.params,
    required this.createdAt,
  });
  final String id;
  final String type;
  final Map<String, Object?> params;
  final DateTime createdAt;
}

/// State of the «العمليات» list: the pages of the cloud's command log (only
/// this user's commands from this device, by the cloud's own rule), the local
/// pending commands above them, and the cancel action.
class OperationsController extends ChangeNotifier {
  OperationsController(this.session);
  final AdminSession session;

  final List<CommandHistoryEntry> items = [];
  List<LocalPendingCommand> pending = const [];
  bool hasMore = false;
  bool loading = false;
  bool loadingMore = false;

  /// The cloud predates the log (404): only the local commands are shown.
  bool unavailable = false;
  String? error;
  int skipped = 0;
  DateTime? updatedAt;
  RemoteStatus? filter;

  /// Rows of the current filter.
  List<CommandHistoryEntry> get visible =>
      filter == null ? items : [for (final e in items) if (e.status == filter) e];

  void setFilter(RemoteStatus? status) {
    filter = status;
    notifyListeners();
  }

  Future<void> _loadPending() async {
    final saved = await session.loadPendingCommands();
    final known = {for (final e in items) e.id};
    final out = <LocalPendingCommand>[];
    for (final c in saved.values) {
      final id = '${c.envelope['id']}';
      if (known.contains(id)) continue;
      final params = c.envelope['params'];
      final iat = c.envelope['iat'];
      out.add(
        LocalPendingCommand(
          id: id,
          type: '${c.envelope['type']}',
          params: params is Map ? params.cast<String, Object?>() : const {},
          createdAt: iat is int
              ? DateTime.fromMillisecondsSinceEpoch(iat, isUtc: true)
              : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        ),
      );
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    pending = out;
  }

  /// Reads the first page again (a refresh).
  Future<void> load() async {
    final client = session.client;
    if (client == null || !session.loggedIn) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await client.commandHistory();
      items
        ..clear()
        ..addAll(page.items);
      hasMore = page.hasMore;
      skipped = page.skipped;
      unavailable = false;
      updatedAt = page.serverTime ?? DateTime.now();
      await session.notifications.observeCommands(
        page.items,
        now: page.serverTime,
      );
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.notFound) {
        unavailable = true;
        items.clear();
        hasMore = false;
      } else {
        error = e.code;
      }
    } on Object {
      error = 'unknown_error';
    }
    await _loadPending();
    loading = false;
    notifyListeners();
  }

  /// The next (older) page: `before` is the last row's `created_at`.
  Future<void> loadMore() async {
    final client = session.client;
    if (client == null || loadingMore || loading || !hasMore || items.isEmpty) {
      return;
    }
    loadingMore = true;
    notifyListeners();
    try {
      final page = await client.commandHistory(before: items.last.createdAt);
      final known = {for (final e in items) e.id};
      items.addAll(page.items.where((e) => !known.contains(e.id)));
      hasMore = page.hasMore && page.items.isNotEmpty;
      skipped += page.skipped;
      await session.notifications.observeCommands(
        page.items,
        now: page.serverTime,
      );
    } on ApiError catch (e) {
      error = e.code;
    } on Object {
      error = 'unknown_error';
    }
    loadingMore = false;
    notifyListeners();
  }

  /// Cancels a command that is still `queued`; null on success, else the
  /// error code (a command the office already took answers 409).
  Future<String?> cancel(CommandHistoryEntry entry) async {
    if (entry.status != RemoteStatus.queued) return 'not_queued';
    try {
      await session.client!.cancelCommand(entry.id);
    } on ApiError catch (e) {
      return e.code;
    }
    await load();
    return null;
  }
}
