import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../data/local_store.dart';
import '../l10n/strings.dart';
import '../printing/print_service.dart';
import '../printing/printer_transport.dart';
import '../printing/receipt_model.dart';

/// Inherited access to the print service (absent in tests that do not print).
class PrintScope extends InheritedNotifier<PrintService> {
  const PrintScope({super.key, required PrintService service, required super.child}) : super(notifier: service);

  static PrintService? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrintScope>()?.notifier;
}

String printerError(S s, String? code) => s.t('prn_${code ?? 'renderFailed'}');

/// Pushed print screens: hero bar whose last action is back (PicPosHeroBar
/// places actions at the end side, as in the app shell).
class _PrintScaffold extends StatelessWidget {
  const _PrintScaffold({required this.title, required this.body, this.actions = const []});
  final String title;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(PicPosTargets.min + PicPosSpacing.sm + MediaQuery.paddingOf(context).top),
          child: SafeArea(
            bottom: false,
            child: PicPosHeroBar(
              title: title,
              actions: [
                ...actions,
                PicPosHeaderAction(
                  key: const Key('printBack'),
                  icon: Icons.arrow_back,
                  label: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
        ),
        body: SafeArea(child: body),
      );
}

/// 48 × 48 icon button used inside list cards.
class _CardIconButton extends StatelessWidget {
  const _CardIconButton({super.key, required this.tooltip, required this.icon, required this.onPressed});
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: PicPosTargets.min,
        child: IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed),
      );
}

String _docTotal(OutboxEntry e) {
  final v = e.payload['total'] ?? e.payload['amount'];
  return v is num ? v.toStringAsFixed(2) : '';
}

/// Printer settings, the retry queue and reprint from history.
class PrintCenterScreen extends StatefulWidget {
  const PrintCenterScreen({super.key});
  @override
  State<PrintCenterScreen> createState() => _PrintCenterScreenState();
}

class _PrintCenterScreenState extends State<PrintCenterScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = PrintScope.maybeOf(context)!;
    final st = p.settings;
    final tt = Theme.of(context).textTheme;
    return _PrintScaffold(
      title: s.t('printing'),
      body: FutureBuilder<List<OutboxEntry>>(
        future: p.history(),
        builder: (context, snap) => ListView(
          padding: const EdgeInsets.all(PicPosSpacing.md),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: PicPosSpacing.md),
              child: Text(s.t('desktopPrintUnavailable'), key: const Key('desktopPrintUnavailable')),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(PicPosSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(PicPosIcons.print),
                      title: Text(st.hasPrinter ? (st.name ?? st.address!) : s.t('noPrinterSelected')),
                      subtitle: st.hasPrinter ? Text(st.address!, textDirection: TextDirection.ltr) : null,
                    ),
                    PicPosQuickAction(
                      key: const Key('choosePrinter'),
                      icon: PicPosIcons.print,
                      label: s.t('choosePrinter'),
                      onPressed: () =>
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrinterPickerScreen())),
                    ),
                    const SizedBox(height: PicPosSpacing.sm),
                    Text(s.t('paperWidth'), style: tt.labelLarge),
                    const SizedBox(height: PicPosSpacing.xs),
                    SegmentedButton<PaperWidth>(
                      style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, PicPosTargets.min))),
                      segments: [
                        ButtonSegment(value: PaperWidth.mm58, label: Text(s.t('mm58'))),
                        ButtonSegment(value: PaperWidth.mm80, label: Text(s.t('mm80'))),
                      ],
                      selected: {st.paper},
                      onSelectionChanged: (v) => p.saveSettings(st.copyWith(paper: v.first)),
                    ),
                    SwitchListTile(
                      key: const Key('printOnSave'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.t('printOnSave')),
                      value: st.printOnSave,
                      onChanged: (v) => p.saveSettings(st.copyWith(printOnSave: v)),
                    ),
                    PicPosQuickAction(
                      key: const Key('testPrint'),
                      icon: PicPosIcons.invoices,
                      label: s.t('testPrint'),
                      onPressed: _busy || !st.hasPrinter
                          ? null
                          : () => _run(() async {
                                final m = ScaffoldMessenger.of(context);
                                try {
                                  await p.testPrint();
                                  m.showSnackBar(SnackBar(content: Text(s.t('printed'))));
                                } on PrinterException catch (e) {
                                  m.showSnackBar(SnackBar(content: Text(printerError(s, e.code))));
                                } catch (_) {
                                  m.showSnackBar(SnackBar(content: Text(printerError(s, null))));
                                }
                              }),
                    ),
                  ],
                ),
              ),
            ),
            if (p.queue.isNotEmpty) ...[
              const SizedBox(height: PicPosSpacing.md),
              Text(s.t('printQueue'), style: tt.titleMedium),
              const SizedBox(height: PicPosSpacing.sm),
              PicPosQuickAction(
                key: const Key('retryPrints'),
                icon: PicPosIcons.sync,
                label: s.t('retryAll'),
                onPressed: _busy ? null : () => _run(p.retryQueue),
              ),
              const SizedBox(height: PicPosSpacing.sm),
              for (final j in p.queue)
                PicPosLineCard(
                  title: '${s.t('kind_${j.kind}')} ${j.number}',
                  meta: '${printerError(s, j.lastError)} · ${j.attempts}×',
                  total: '',
                  trailing: _CardIconButton(
                    tooltip: s.t('discard'),
                    icon: Icons.close,
                    onPressed: () => p.discardJob(j.globalId),
                  ),
                ),
            ],
            const SizedBox(height: PicPosSpacing.md),
            Text(s.t('printHistory'), style: tt.titleMedium),
            const SizedBox(height: PicPosSpacing.sm),
            if ((snap.data ?? const []).isEmpty) Text(s.t('nothingPending')),
            for (final e in snap.data ?? const <OutboxEntry>[])
              PicPosLineCard(
                key: Key('doc-${e.globalId}'),
                title: '${s.t('kind_${e.kind}')} ${PrintService.numberOf(e)}',
                meta: e.status == OutboxStatus.accepted ? s.t('accepted') : s.t(e.status.name),
                total: _docTotal(e),
                trailing: _CardIconButton(
                  key: Key('reprint-${e.globalId}'),
                  tooltip: s.t('reprint'),
                  icon: PicPosIcons.print,
                  onPressed: _busy ? null : () => _run(() => p.printEntry(e, reprint: true)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Paired Bluetooth devices; tapping one makes it the default printer.
class PrinterPickerScreen extends StatefulWidget {
  const PrinterPickerScreen({super.key});
  @override
  State<PrinterPickerScreen> createState() => _PrinterPickerScreenState();
}

class _PrinterPickerScreenState extends State<PrinterPickerScreen> {
  Future<List<PrinterDevice>>? _devices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devices ??= PrintScope.maybeOf(context)!.discover();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = PrintScope.maybeOf(context)!;
    return _PrintScaffold(
      title: s.t('choosePrinter'),
      actions: [
        PicPosHeaderAction(
          key: const Key('printerRefresh'),
          icon: PicPosIcons.sync,
          label: s.t('refresh'),
          onPressed: () => setState(() => _devices = p.discover()),
        ),
      ],
      body: FutureBuilder<List<PrinterDevice>>(
        future: _devices,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final err = snap.error;
          final list = snap.data ?? const <PrinterDevice>[];
          return ListView(
            padding: const EdgeInsets.all(PicPosSpacing.md),
            children: [
              Text(s.t('pairHint')),
              const SizedBox(height: PicPosSpacing.md),
              if (err != null)
                Text(err is PrinterException ? printerError(s, err.code) : s.t('prn_connectFailed'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              if (err == null && list.isEmpty) Text(s.t('noPairedPrinters')),
              for (final d in list)
                Card(
                  child: ListTile(
                    key: Key('printer-${d.address}'),
                    minVerticalPadding: PicPosSpacing.sm,
                    leading: const Icon(PicPosIcons.print),
                    title: Text(d.name.isEmpty ? d.address : d.name),
                    subtitle: Text(d.address, textDirection: TextDirection.ltr),
                    trailing: p.settings.address == d.address ? const Icon(Icons.check) : null,
                    onTap: () async {
                      await p.saveSettings(p.settings.copyWith(address: d.address, name: d.name));
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
/// Snackbar text after a print attempt.
String printOutcomeText(S s, PrintOutcome o) => o.status == PrintStatus.printed
    ? '${s.t('printed')} — ${o.number}'
    : '${s.t('printQueued')} (${printerError(s, o.error)})';
