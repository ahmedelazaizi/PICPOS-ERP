import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/i18n/tr.dart';
import '../core/widgets/app_toast.dart';
import '../data/providers/providers.dart';
import '../data/providers/quick_sale_policy_providers.dart';
import '../domain/models/quick_sale_policy.dart';
import '../domain/repositories/settings_repository.dart';
import 'cash_drawer_service.dart';
import 'should_open_drawer.dart';

Future<void> openDrawerAfterCashVoucher(
  WidgetRef ref,
  BuildContext context,
) async {
  if (kIsWeb) return;
  final settings = ref.read(settingsRepositoryProvider);
  try {
    final enabled =
        (await settings.getSetting('pos_open_drawer_on_print')) !=
        'false';
    if (!shouldOpenDrawer(trigger: DrawerTrigger.voucher, enabled: enabled))
      return;
  } catch (e) {
    debugPrint('[CashVoucher-Drawer] setting error: $e');
    if (context.mounted) {
      AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
    }
    return;
  }

  final opened = await _pulseDrawer(settings);
  if (!opened && context.mounted) {
    AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
  }
}

Future<void> openDrawerAfterShiftClose(
  WidgetRef ref,
  BuildContext context, {
  required bool enabled,
}) async {
  if (kIsWeb ||
      !shouldOpenDrawer(trigger: DrawerTrigger.shiftClose, enabled: enabled))
    return;
  final settings = ref.read(settingsRepositoryProvider);
  final opened = await _pulseDrawer(settings);
  if (!opened && context.mounted) {
    AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
  }
}

Future<void> openDrawerAfterConfiguredShiftClose(
  WidgetRef ref,
  BuildContext context,
) async {
  if (kIsWeb) return;
  final settings = ref.read(settingsRepositoryProvider);
  try {
    final policy = await ref.read(quickSalePolicyProvider.future);
    final enabled = policy.isOn(
      kQuickSaleRows.firstWhere((row) => row.id == 'drawer'),
    );
    if (!shouldOpenDrawer(trigger: DrawerTrigger.shiftClose, enabled: enabled))
      return;
    final opened = await _pulseDrawer(settings);
    if (!opened && context.mounted) {
      AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
    }
  } catch (e) {
    debugPrint('[ShiftClose-Drawer] $e');
    if (context.mounted) {
      AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
    }
  }
}

Future<void> openDrawerAfterConfiguredShiftOpen(
  WidgetRef ref,
  BuildContext context, {
  QuickSaleRow? row,
}) async {
  if (kIsWeb) return;
  final settings = ref.read(settingsRepositoryProvider);
  try {
    final shiftRow =
        row ?? kQuickSaleRows.firstWhere((r) => r.id == 'drawerShiftOpen');
    final shiftSetting = await settings.getSetting(shiftRow.settingKey);
    final drawerSetting = await settings.getSetting('pos_open_drawer_on_print');
    if (!shouldOpenDrawer(
      trigger: DrawerTrigger.shiftOpen,
      enabled: drawerSetting != 'false',
      shiftOpenEnabled: shiftSetting == 'true',
    ))
      return;
    final opened = await _pulseDrawer(settings);
    if (!opened && context.mounted) {
      AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
    }
  } catch (e) {
    debugPrint('[ShiftOpen-Drawer] $e');
    if (context.mounted) {
      AppToast.show(context, tr('تعذّر فتح الدرج'), type: ToastType.warning);
    }
  }
}

Future<bool> _pulseDrawer(ISettingsRepository settings) async {
  try {
    final drawerPrinter = await settings.getSetting('cash_drawer_printer');
    final receiptPrinter = drawerPrinter?.isNotEmpty == true
        ? drawerPrinter
        : await settings.getSetting('receipt_printer');
    final opened = await CashDrawerService().openDrawer(
      printerName: receiptPrinter?.isNotEmpty == true ? receiptPrinter : null,
    );
    if (!opened) debugPrint('[CashDrawer-Trigger] Pulse returned false');
    return opened;
  } catch (e) {
    debugPrint('[CashDrawer-Trigger] $e');
    return false;
  }
}
