import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';

/// Predictive item search over the office's existing search endpoint
/// (`GET /items?q=`): debounced, at least 2 characters, stale answers are
/// dropped (a newer keystroke wins), and when the office cannot be reached the
/// items seen in earlier answers are filtered locally with the shared matcher.
class ItemSuggestEngine extends ChangeNotifier {
  ItemSuggestEngine({
    required this.search,
    this.debounce = const Duration(milliseconds: 250),
    this.limit = 8,
    this.localItems,
    this.searchWasOffline,
  });

  final Future<List<WhItem>> Function(String query) search;
  final Duration debounce;
  final int limit;
  final Iterable<WhItem> Function()? localItems;
  final bool Function()? searchWasOffline;

  List<WhItem> items = const [];
  bool loading = false;
  bool noResults = false;

  /// True when [items] came from the local cache because the office failed.
  bool fromCache = false;
  int highlight = 0;

  Timer? _timer;
  int _seq = 0;
  bool _disposed = false;
  final _known = <int, WhItem>{};

  bool get hasItems => items.isNotEmpty;
  bool get visible => items.isNotEmpty || noResults || loading;
  WhItem? get current => items.isEmpty ? null : items[highlight.clamp(0, items.length - 1)];

  /// A barcode-looking text goes to the exact lookup, never to name search.
  static bool looksLikeBarcode(String s) {
    final normalized = normalizeSearchText(s);
    return RegExp(r'^[0-9A-Za-z\-]{6,}$').hasMatch(normalized) && RegExp(r'\d').hasMatch(normalized);
  }

  static bool wantsSuggestions(String text) {
    final t = text.trim();
    return normalizeSearchText(t).runes.length >= 2;
  }

  void onText(String text) {
    _timer?.cancel();
    _seq++;
    if (!wantsSuggestions(text)) {
      clear();
      return;
    }
    final cached = _localMatches(text);
    if (cached.isNotEmpty) {
      items = cached;
      fromCache = true;
      noResults = false;
      highlight = 0;
      notifyListeners();
    }
    _timer = Timer(debounce, () => unawaited(_run(text.trim())));
  }

  /// Runs the pending query right now (Enter before the debounce fired).
  Future<void> flush(String text) async {
    if (!wantsSuggestions(text)) return;
    _timer?.cancel();
    await _run(text.trim());
  }

  bool get pending => _timer?.isActive ?? false;

  Future<void> _run(String query) async {
    final seq = ++_seq;
    loading = true;
    notifyListeners();
    List<WhItem> found;
    var cached = false;
    try {
      found = await search(query);
      cached = searchWasOffline?.call() ?? false;
      for (final i in found) {
        _known[i.id] = i;
      }
      found = _localMatches(query);
    } on ApiError catch (error) {
      cached = error.kind == ApiErrorKind.network || error.kind == ApiErrorKind.unavailable;
      if (!cached) _known.clear();
      found = cached ? _localMatches(query) : const [];
    } on Object {
      found = _localMatches(query);
      cached = true;
    }
    if (_disposed || seq != _seq) return; // stale: a newer keystroke won
    items = found.take(limit).toList();
    noResults = items.isEmpty;
    fromCache = cached && items.isNotEmpty;
    loading = false;
    highlight = 0;
    notifyListeners();
  }

  List<WhItem> _localMatches(String query) => ProductSearchIndex<WhItem>(
    {...{for (final p in localItems?.call() ?? const <WhItem>[]) p.id: p}, ..._known}.values,
    name: (product) => product.name, code: (product) => product.code,
    barcodes: (product) => [if (product.barcode != null) product.barcode!],
  ).search(query, limit: limit);

  void move(int delta) {
    if (items.isEmpty) return;
    highlight = (highlight + delta).clamp(0, items.length - 1);
    notifyListeners();
  }

  void clear() {
    _timer?.cancel();
    _seq++;
    if (items.isEmpty && !noResults && !loading && highlight == 0) return;
    items = const [];
    noResults = false;
    loading = false;
    fromCache = false;
    highlight = 0;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Key handler for a field wired to an [ItemSuggestEngine]: arrow up/down move
/// the highlighted suggestion.
KeyEventResult itemSuggestKey(ItemSuggestEngine engine, KeyEvent event) {
  if (event is KeyUpEvent || !engine.hasItems) return KeyEventResult.ignored;
  if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
    engine.move(1);
    return KeyEventResult.handled;
  }
  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
    engine.move(-1);
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

/// The dropdown (inline, under the field): name, code · barcode and a stock
/// hint per item; a «no results» row; a small «saved results» note offline.
class ItemSuggestPanel extends StatelessWidget {
  const ItemSuggestPanel({super.key, required this.engine, required this.onPick});
  final ItemSuggestEngine engine;
  final ValueChanged<WhItem> onPick;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        if (!engine.visible) return const SizedBox.shrink();
        final t = S.of(context);
        final scheme = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: Material(
            key: const Key('wh.suggestions'),
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            color: scheme.surface,
            child: SingleChildScrollView(
              child: Column(children: [
                if (engine.loading && engine.items.isEmpty)
                  const Padding(padding: EdgeInsets.all(PicPosSpacing.md), child: LinearProgressIndicator()),
                if (engine.noResults && !engine.loading)
                  Padding(
                    key: const Key('wh.noResults'),
                    padding: const EdgeInsets.all(PicPosSpacing.md),
                    child: Text(t('searchNoResults')),
                  ),
                if (engine.fromCache)
                  Padding(
                    key: const Key('wh.cachedResults'),
                    padding: const EdgeInsets.fromLTRB(PicPosSpacing.md, PicPosSpacing.sm, PicPosSpacing.md, 0),
                    child: Text(t('searchSavedResults'), style: tt.bodySmall),
                  ),
                for (var i = 0; i < engine.items.length; i++) _row(context, t, tt, scheme, engine.items[i], i),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, Tr t, TextTheme tt, ColorScheme scheme, WhItem item, int index) {
    final stock = [
      for (final s in item.stock.take(2))
        if (!s.blind) '${t('stockIn', {'wh': s.warehouse ?? '${s.warehouseId}'})} ${s.quantity}',
    ].join(' · ');
    return InkWell(
      key: ValueKey('wh.suggestion-${item.id}'),
      onTap: () => onPick(item),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        color: index == engine.highlight ? scheme.primaryContainer : null,
        padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md, vertical: PicPosSpacing.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
          Text(
            [item.code, if (item.barcode != null) item.barcode!, if (stock.isNotEmpty) stock].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall,
          ),
        ]),
      ),
    );
  }
}
