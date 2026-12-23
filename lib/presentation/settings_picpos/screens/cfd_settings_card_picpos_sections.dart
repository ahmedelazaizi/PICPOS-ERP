part of 'settings_picpos_screen.dart';

extension _CfdSettingsCardPicposSectionsX on _CFDSettingsCardState {
  Widget _buildStatusBadge() {
    final connected = _cfd.isConnected;
    final enabled = _cfd.enabled;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: !enabled
            ? Colors.grey.withValues(alpha: 0.1)
            : connected
                ? AppColors.success.withValues(alpha: 0.1)
                : AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        !enabled
            ? tr('معطل')
            : connected
                ? _cfd.statusText
                : tr('غير متصل'),
        style: TextStyle(
          color: !enabled
              ? Colors.grey
              : connected
                  ? AppColors.success
                  : AppColors.error,
          fontSize: FontScale.micro,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
