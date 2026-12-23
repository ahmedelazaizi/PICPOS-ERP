part of 'settings_picpos_screen.dart';

extension _NetworkModeSettingsPicposSectionsX on _NetworkModeSettingsState {
  Widget _buildModeChip(NetworkMode mode, String label, IconData icon) {
    final syncRepo = ref.read(syncRepositoryProvider);
    final isSelected = syncRepo.mode == mode;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: IconScale.action,
        color: isSelected ? Colors.white : context.picposMuted,
      ),
      label: Text(
        label,
        style: TextStyle(color: isSelected ? Colors.white : null),
      ),
      selected: isSelected,
      selectedColor: AppColors.primary,
      onSelected: null, // display only (A1)
    );
  }
}
