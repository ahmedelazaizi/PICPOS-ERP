import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../printing/pos_printing.dart';
import 'print_settings_block.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.onOpenPairing, this.printing});
  final VoidCallback onOpenPairing;

  /// Receipt printing choice (desktop printer / Bluetooth / PDF); null in a
  /// preview without a printing controller.
  final PosPrinting? printing;

  /// Signing out ends the cashier session (the tablet stays paired): ask first.
  Future<void> _confirmSignOut(BuildContext context) async {
    final t = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('signout.dialog'),
        title: Text(t('signOut')),
        content: Text(t('signOutConfirmBody')),
        actions: [
          TextButton(
            key: const Key('signout.cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const Key('signout.confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('signOut')),
          ),
        ],
      ),
    );
    if (confirmed == true) onOpenPairing();
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PicPosPageHeader(
        title: t('navSettings'),
        subtitle: t('settingsSub'),
        icon: Icons.settings_outlined,
        actions: [StatusPill(label: t('previewStatus'), tone: PicPosTone.warning, icon: Icons.visibility_outlined)],
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
          Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PicPosBlock(title: t('navSettings'), child: const PicPosLanguageThemeControls()),
                const SizedBox(height: PicPosSpacing.lg),
                if (printing != null)
                  PrintSettingsBlock(printing: printing!)
                else
                  PicPosBlock(title: t('printer'), child: Text(t('printerMsg'), style: tt.bodyMedium)),
                const SizedBox(height: PicPosSpacing.lg),
                PicPosBlock(
                  title: t('cashierAccount'),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      key: const Key('settings.signOut'),
                      onPressed: () => _confirmSignOut(context),
                      icon: const Icon(Icons.logout),
                      label: Text(t('signOut')),
                    ),
                  ),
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
