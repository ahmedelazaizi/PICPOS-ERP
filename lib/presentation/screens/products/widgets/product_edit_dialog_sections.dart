part of 'product_edit_dialog.dart';

extension _ProductEditDialogSectionsX on _ProductEditDialogState {
  Widget _buildLockedBanner() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.amber.withValues(alpha: 0.14)
            : Colors.amber.shade50,
        border: Border.all(color: Colors.amber.shade300),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsBold.lock, color: Colors.amber.shade800, size: IconScale.action),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr('هذا الصنف تم إنشاؤه على السيرفر — التعديل متاح من شاشة السيرفر فقط.'),
              style: TextStyle(
                color: isDark ? Colors.amber.shade200 : Colors.amber.shade900,
                fontSize: FontScale.bodySmall,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
