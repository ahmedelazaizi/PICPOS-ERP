import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show WhItem;
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../session/wh_session.dart' show errorCode;
import '../sync/wh_ops.dart';
import '../sync/wh_outbox.dart';
import 'item_suggest.dart';
import 'wh_page.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Isolates a number / code so it keeps its own direction inside Arabic text
/// (a negative variance would otherwise flip: "-7" reads "7-").
String ltr(Object? value) => '\u2066$value\u2069';

/// Scan-first input: focused on open, a hardware (wedge) scanner types the
/// code and presses Enter; the camera button is the fallback. The soft
/// keyboard is not forced open by the scanner's input.
///
/// Typing an item NAME (2+ characters, not barcode-shaped) shows predictive
/// suggestions from the office's search endpoint; tapping one (or Enter on the
/// highlighted one) calls [onPickItem], or, when that is null, [onScan] with the
/// item's barcode (code if it has none) so existing callers keep working.
/// Pass `predictive: false` for a plain scan field.
class ScanField extends StatefulWidget {
  const ScanField({super.key, required this.ops, required this.onScan, this.label, this.predictive = true, this.onPickItem});
  final WhOps ops;
  final ValueChanged<String> onScan;
  final String? label;
  final bool predictive;
  final ValueChanged<WhItem>? onPickItem;

  @override
  State<ScanField> createState() => _ScanFieldState();
}

class _ScanFieldState extends State<ScanField> {
  final _c = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: (_, e) => itemSuggestKey(_engine, e));
  late final _engine = ItemSuggestEngine(
    localItems: () => widget.ops.can(Perm.inventoryView) ? widget.ops.session.catalog.items : const [],
    searchWasOffline: () => widget.ops.session.catalog.lastSearchWasOffline,
    search: (q) => widget.ops.online((c) => widget.ops.session.catalog.search(c, q)));

  @override
  void dispose() {
    _engine.dispose();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _pick(WhItem item) {
    _c.clear();
    _engine.clear();
    if (widget.onPickItem != null) {
      widget.onPickItem!(item);
    } else {
      final code = normalizeScan(item.barcode ?? item.code);
      if (code.isNotEmpty) widget.onScan(code);
    }
    _focus.requestFocus();
  }

  Future<void> _submit(String raw) async {
    // A barcode (scanner burst + Enter) never waits for suggestions.
    if (widget.predictive && !ItemSuggestEngine.looksLikeBarcode(raw) &&
        ItemSuggestEngine.wantsSuggestions(raw)) {
      if (!_engine.hasItems || _engine.pending) await _engine.flush(raw);
      final item = _engine.current;
      if (item != null && mounted) return _pick(item);
    }
    final code = normalizeScan(raw);
    _engine.clear();
    _c.clear();
    if (code.isNotEmpty) widget.onScan(code);
    _focus.requestFocus();
  }

  Future<void> _camera() async {
    final code = await widget.ops.scanner(context, qr: false);
    if (code != null && mounted) _submit(code);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('scan.field'),
            controller: _c,
            focusNode: _focus,
            autofocus: true,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            onChanged: widget.predictive ? _engine.onText : null,
            onSubmitted: _submit,
            decoration: InputDecoration(labelText: widget.label ?? t('scanOrType'), prefixIcon: const Icon(Icons.qr_code_scanner)),
          ),
        ),
        const SizedBox(width: PicPosSpacing.sm),
        IconButton.filled(
          key: const Key('scan.camera'),
          tooltip: t('scanCamera'),
          constraints: const BoxConstraints.tightFor(width: PicPosTargets.primary, height: PicPosTargets.primary),
          onPressed: _camera,
          icon: const Icon(Icons.photo_camera_outlined),
        ),
      ]),
      if (widget.predictive) ItemSuggestPanel(engine: _engine, onPick: _pick),
    ]);
  }
}

/// Big numeric keypad (digits, decimal point, backspace). The value is a
/// string so decimals are never rounded on the phone.
class QtyKeypad extends StatelessWidget {
  const QtyKeypad({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  void _press(String k) {
    if (k == '<') return onChanged(value.isEmpty ? '' : value.substring(0, value.length - 1));
    if (k == '.' && (value.contains('.') || value.isEmpty)) return onChanged(value.isEmpty ? '0.' : value);
    if (value == '0' && k != '.') return onChanged(k);
    if (value.length < 12) onChanged('$value$k');
  }

  @override
  Widget build(BuildContext context) {
    const keys = ['7', '8', '9', '4', '5', '6', '1', '2', '3', '.', '0', '<'];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(value.isEmpty ? '0' : value, key: const Key('qty.display'), style: Theme.of(context).textTheme.displaySmall),
        const SizedBox(height: PicPosSpacing.sm),
        for (var r = 0; r < 4; r++)
          Row(children: [
            for (var c = 0; c < 3; c++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  // A MINIMUM height: the key grows with its label at a large text scale.
                  child: FilledButton.tonal(
                    key: Key('qty.key.${keys[r * 3 + c]}'),
                    style: FilledButton.styleFrom(minimumSize: const Size(PicPosTargets.min, PicPosTargets.primary)),
                    onPressed: () => _press(keys[r * 3 + c]),
                    child: keys[r * 3 + c] == '<' ? const Icon(Icons.backspace_outlined) : Text(keys[r * 3 + c], style: Theme.of(context).textTheme.headlineSmall),
                  ),
                ),
              ),
          ]),
      ]),
    );
  }
}

/// Bottom sheet with the keypad. Returns the confirmed quantity or null.
Future<String?> askQuantity(BuildContext context, {required String title, String initial = ''}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QtySheet(title: title, initial: initial),
  );
}

class _QtySheet extends StatefulWidget {
  const _QtySheet({required this.title, required this.initial});
  final String title;
  final String initial;
  @override
  State<_QtySheet> createState() => _QtySheetState();
}

class _QtySheetState extends State<_QtySheet> {
  late String _v = widget.initial;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final ok = (double.tryParse(_v) ?? -1) >= 0 && _v.isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(PicPosSpacing.lg, 0, PicPosSpacing.lg, PicPosSpacing.lg),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: PicPosSpacing.sm),
          QtyKeypad(value: _v, onChanged: (v) => setState(() => _v = v)),
          const SizedBox(height: PicPosSpacing.md),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(PicPosTargets.primary)),
                  onPressed: () => Navigator.pop(context),
                  child: Text(t('cancel'))),
            ),
            const SizedBox(width: PicPosSpacing.md),
            Expanded(
              child: FilledButton(
                key: const Key('qty.confirm'),
                style: whSaveStyle(),
                onPressed: ok ? () => Navigator.pop(context, _v.endsWith('.') ? _v.substring(0, _v.length - 1) : _v) : null,
                child: Text(t('confirm')),
              ),
            ),
          ]),
        ])),
      ),
    );
  }
}

/// Persistent strip under the app bar: offline / sign-in needed / queue size.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.sync});
  final WhSyncState sync;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final text = sync.needsLogin
            ? t('bannerLogin', {'n': '${sync.pending}'})
            : !sync.online
                ? t('bannerOffline', {'n': '${sync.pending}'})
                : sync.pending > 0
                    ? t('bannerPending', {'n': '${sync.pending}'})
                    : sync.foreign > 0
                        ? t('bannerForeign', {'n': '${sync.foreign}'})
                        : null;
        if (text == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return Material(
          key: const Key('banner'),
          color: sync.online && !sync.needsLogin ? scheme.secondaryContainer : scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.lg, vertical: PicPosSpacing.sm),
            child: Row(children: [
              Icon(sync.online && !sync.needsLogin ? PicPosIcons.sync : PicPosIcons.offline, size: 20),
              const SizedBox(width: PicPosSpacing.sm),
              Expanded(child: Text(text)),
            ]),
          ),
        );
      },
    );
  }
}

/// Shows a refusal with its reason text (no raw server messages).
void showFailure(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(S.errorText(context, errorCode(error))),
      backgroundColor: Theme.of(context).colorScheme.error,
    ));
}

/// The office REFUSED an operation the user just queued: say so with the
/// reason ([key] is `receiptRejected` / `opRejected`), never "sent".
void showRejected(BuildContext context, String key, String code) {
  final t = S.of(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      key: const Key('rejected.snack'),
      content: Text(t(key, {'why': S.errorText(context, code)})),
      backgroundColor: Theme.of(context).colorScheme.error,
      duration: const Duration(seconds: 8),
    ));
}

/// Result of a queued operation: success only for what the office accepted.
void showOutcome(BuildContext context, SendOutcome r, {required String sent, required String saved, String rejectedKey = 'opRejected'}) {
  if (r.rejectedCode != null) return showRejected(context, rejectedKey, r.rejectedCode!);
  showDone(context, r.accepted ? sent : saved);
}

void showDone(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
