part of 'scale_plu_picpos_screen.dart';

extension _ScalePanelsPicposSectionsX on _ScalePanelsPicposMixin {
  Widget _buildScaleTypeBadge(String scaleType) {
    final (label, color) = switch (scaleType) {
      'weight' => (tr('ميزان'), AppColors.success),
      'weightByPiece' => (tr('حبة'), AppColors.info),
      'display' => (tr('عرض'), AppColors.warning),
      _ => (tr('عدد'), context.picposMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: FontScale.micro, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
