import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../scan/camera_scan_view.dart';
import '../session/wh_session.dart';
import '../sync/wh_outbox.dart';
import '../widgets/item_suggest.dart';
import '../widgets/lookup_card.dart';
import '../widgets/wh_hero.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Read-only item and stock lookup. Needs the desktop (no offline catalog yet);
/// when it cannot be reached it says so instead of showing stale numbers.
/// A hardware (wedge) scanner types the code and presses Enter into the field.
class LookupPage extends StatefulWidget {
  const LookupPage({super.key, required this.session, this.scanner = scanWithCamera, this.sync});
  final WhSession session;

  /// Connection state shown in the hero bar (the shell passes its own).
  final WhSyncState? sync;
  final Future<String?> Function(BuildContext context, {bool qr}) scanner;

  @override
  State<LookupPage> createState() => _LookupPageState();
}

class _LookupPageState extends State<LookupPage> {
  final _field = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: (_, e) => itemSuggestKey(_engine, e));
  late final _engine = ItemSuggestEngine(
    localItems: () => widget.session.info?.can(Perm.inventoryView) == true ? widget.session.catalog.items : const [],
    searchWasOffline: () => widget.session.catalog.lastSearchWasOffline,
    search: (q) => widget.session.catalog.search(widget.session.client!, q));
  List<WhItem>? _items;
  String? _error;
  bool _busy = false;
  bool _cached = false;

  @override
  void dispose() {
    _engine.dispose();
    _focus.dispose();
    _field.dispose();
    super.dispose();
  }

  /// A suggestion was chosen: show that item (its stock came with it).
  void _pick(WhItem item) {
    _cached = _engine.fromCache;
    _engine.clear();
    setState(() {
      _items = [item];
      _error = null;
    });
  }

  /// Enter: an exact barcode goes straight to the lookup; a typed name takes the
  /// highlighted suggestion; anything else falls back to the full search.
  Future<void> _submit() async {
    final text = _field.text.trim();
    if (!ItemSuggestEngine.looksLikeBarcode(text) && ItemSuggestEngine.wantsSuggestions(text)) {
      if (!_engine.hasItems || _engine.pending) await _engine.flush(text);
      final item = _engine.current;
      if (item != null && mounted) return _pick(item);
    }
    _engine.clear();
    await _search();
  }

  Future<void> _search([String? scanned]) async {
    final text = (scanned ?? _field.text).trim();
    if (text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = widget.session.client!;
      final items = scanned != null || ItemSuggestEngine.looksLikeBarcode(text)
          ? await api.itemsByBarcode(normalizeScan(text))
          : await api.searchItems(text);
      if (mounted) setState(() { _items = items; _cached = false; });
    } on Object catch (e) {
      await widget.session.refresh().catchError((_) {}); // revoked/expired -> routed by the session
      if (mounted) {
        setState(() {
          _items = null;
          _error = errorCode(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _camera() async {
    final code = await widget.scanner(context, qr: false);
    if (code == null || !mounted) return;
    _field.text = code;
    await _search(code);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final items = _items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WhHeroBar(title: t('navLookup'), sync: widget.sync),
      Padding(
        padding: const EdgeInsets.all(PicPosSpacing.lg),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('lookup.field'),
              controller: _field,
              focusNode: _focus,
              autofocus: true,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.search,
              onChanged: _engine.onText,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(labelText: t('scanOrType'), prefixIcon: const Icon(PicPosIcons.search)),
            ),
          ),
          const SizedBox(width: PicPosSpacing.sm),
          IconButton.filled(
            key: const Key('lookup.camera'),
            tooltip: t('scanCamera'),
            constraints: const BoxConstraints.tightFor(width: PicPosTargets.primary, height: PicPosTargets.primary),
            onPressed: _busy ? null : _camera,
            icon: const Icon(Icons.photo_camera_outlined),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.lg),
        child: ItemSuggestPanel(engine: _engine, onPick: _pick),
      ),
      Expanded(
        child: _busy
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(PicPosSpacing.lg),
                    child: Text(S.errorText(context, _error!),
                        key: const Key('lookup.error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  )
                : items == null
                    ? EmptyState(icon: PicPosIcons.scan, title: t('navLookup'), message: t('lookupHint'))
                    : items.isEmpty
                        ? EmptyState(icon: Icons.search_off, title: t('navLookup'), message: t('lookupNone'))
                        : ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
                            for (final item in items) LookupItemCard(item: item, cached: _cached),
                          ]),
      ),
    ]);
  }
}