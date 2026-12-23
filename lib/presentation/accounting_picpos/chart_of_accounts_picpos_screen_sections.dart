part of 'chart_of_accounts_picpos_screen.dart';

extension _ChartOfAccountsPicposScreenSectionsX on _ChartOfAccountsPicPosScreenState {
  Future<void> _handleExport() async {
    try {
      final path = await _coaService.exportCoa();
      if (path != null && mounted) {
        AppToast.show(context, tr('تم تصدير الدليل بنجاح إلى: {path}', {'path': path}), type: ToastType.success);
      }
    } catch (e) {
      if (mounted) AppToast.show(context, tr('فشل التصدير: {e}', {'e': e}), type: ToastType.error);
    }
  }
}
