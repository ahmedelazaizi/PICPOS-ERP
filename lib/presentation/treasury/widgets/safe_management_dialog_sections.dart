part of 'safe_management_dialog.dart';

extension _SafeManagementDialogSectionsX on _SafeManagementScreenState {
  // ═══════════════════════════════════════════════════════════════════════
  // HELPERS
  // ═══════════════════════════════════════════════════════════════════════

  Color _colorForType(String type) {
    switch (type) {
      case 'cash': return AppColors.success;
      case 'click': return const Color(0xFF8B5CF6);
      case 'bank': return AppColors.info;
      default: return const Color(0xFFEA580C);
    }
  }
}
