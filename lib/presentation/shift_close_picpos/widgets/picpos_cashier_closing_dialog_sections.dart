part of 'picpos_cashier_closing_dialog.dart';

extension _PicposCashierClosingDialogSectionsX on _PicposCashierClosingDialogState {
  // ═══════════════════════════════════════════════════════════════════
  // RECONCILIATION TABLE (per-channel)
  // ═══════════════════════════════════════════════════════════════════

  String _fmt(double v) =>
      '${v.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';
}
