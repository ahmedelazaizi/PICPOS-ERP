import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../session/wh_session.dart';
import '../sync/wh_ops.dart';
import 'printer_settings_page.dart';

/// Asks before wiping the pairing; returns true when confirmed.
Future<bool> confirmUnpair(BuildContext context) async {
  final t = S.of(context);
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('unpair')),
          content: Text(t('unpairBody')),
          actions: [
            TextButton(key: const Key('unpair.cancel'), onPressed: () => Navigator.pop(ctx, false), child: Text(t('cancel'))),
            FilledButton(key: const Key('unpair.confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(t('confirm'))),
          ],
        ),
      ) ??
      false;
}

/// Manual unpair: refused (message, nothing deleted) while operations are
/// unsent; otherwise asks for confirmation and wipes (URG-1).
Future<void> unpairGuarded(BuildContext context, WhSession session) async {
  final t = S.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final unsent = await session.unsentNow();
  if (unsent > 0) {
    messenger.showSnackBar(SnackBar(key: const Key('unpair.blocked'), content: Text(t('unpairBlocked', {'n': '$unsent'}))));
    return;
  }
  if (!context.mounted || !await confirmUnpair(context)) return;
  final blocked = await session.tryUnpair();
  if (blocked > 0) {
    messenger.showSnackBar(SnackBar(key: const Key('unpair.blocked'), content: Text(t('unpairBlocked', {'n': '$blocked'}))));
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.session, this.ops});
  final WhSession session;
  final WhOps? ops;

  /// Signing out ends the session (the pairing stays): ask first.
  Future<void> _confirmSignOut(BuildContext context) async {
    final t = S.of(context);
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            key: const Key('signout.dialog'),
            title: Text(t('signOut')),
            content: Text(t('signOutBody')),
            actions: [
              TextButton(key: const Key('signout.cancel'), onPressed: () => Navigator.pop(ctx, false), child: Text(t('cancel'))),
              FilledButton(key: const Key('signout.confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(t('signOut'))),
            ],
          ),
        ) ??
        false;
    if (confirmed) session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PicPosPageHeader(title: t('navSettings'), subtitle: t('settingsSub'), icon: Icons.settings_outlined),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
          Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PicPosBlock(title: t('navSettings'), child: const PicPosLanguageThemeControls()),
                const SizedBox(height: PicPosSpacing.lg),
                PicPosBlock(
                  title: t('account'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(session.info?.displayName ?? '—', style: tt.titleMedium),
                    const SizedBox(height: PicPosSpacing.sm),
                    OutlinedButton.icon(
                      key: const Key('settings.signOut'),
                      onPressed: () => _confirmSignOut(context),
                      icon: const Icon(Icons.logout),
                      label: Text(t('signOut')),
                    ),
                  ]),
                ),
                if (ops != null) ...[
                  const SizedBox(height: PicPosSpacing.lg),
                  PicPosBlock(
                    title: t('printerTitle'),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ops!.printer.hasPrinter ? t('printerCurrent', {'name': ops!.printer.printerName ?? ''}) : t('noPrinterConnected'),
                          key: const Key('settings.printerStatus')),
                      const SizedBox(height: PicPosSpacing.sm),
                      OutlinedButton.icon(
                        key: const Key('settings.printer'),
                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PrinterSettingsPage(ops: ops!))),
                        icon: const Icon(Icons.print_outlined),
                        label: Text(t('choosePrinter')),
                      ),
                    ]),
                  ),
                ],
                const SizedBox(height: PicPosSpacing.lg),
                PicPosBlock(
                  title: t('pairing'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('pairedTo', {'name': session.info?.branchName ?? '${session.branchId ?? ''}'})),
                    Text(session.serverUrl?.host ?? '', textDirection: TextDirection.ltr, style: tt.bodySmall),
                    const SizedBox(height: PicPosSpacing.sm),
                    OutlinedButton.icon(
                      key: const Key('settings.unpair'),
                      onPressed: () => unpairGuarded(context, session),
                      icon: const Icon(Icons.link_off),
                      label: Text(t('unpair')),
                    ),
                  ]),
                ),
                const SizedBox(height: PicPosSpacing.lg),
                PicPosBlock(
                  title: t('about'),
                  child: Text('${t('appTitle')} · ${t('version', {'v': kAppVersion})}', style: tt.bodyMedium),
                ),
              ]),
            ),
          ),
        ]),
      ),
    ]);
  }
}
