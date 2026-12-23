part of 'scale_plu_picpos_screen.dart';

extension _ScaleLogicPicposSectionsX on _ScaleLogicPicposMixin {
  void _showExportErrorDialog(
    LabelScale scale,
    LabelScaleBrand brand,
    LabelScaleConnection connection,
    PLUUploadResult result,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title:  Row(
          children: [
            const Icon(PhosphorIconsBold.warning, color: AppColors.error),
            const SizedBox(width: 8),
            Text(tr('فشل ترحيل جميع الأصناف')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('الميزان: {p0}', {'p0': scale.name})),
            Text(tr('العلامة التجارية: {p0}', {'p0': brand.name.toUpperCase()})),
            Text(tr('نوع الاتصال: {p0}', {'p0': connection == LabelScaleConnection.tcp ? "TCP/IP" : "Serial"})),
            Text('IP: ${scale.ipAddress}:${scale.port}'),
            const SizedBox(height: 12),
            Text(tr('الأصناف: {p0} — نجاح: {p1} — فشل: {p2}', {'p0': result.total, 'p1': result.success, 'p2': result.failed})),
            if (result.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
               Text(tr('الأخطاء:'), style: const TextStyle(fontWeight: FontWeight.bold)),
              Container(
                constraints: const BoxConstraints(maxHeight: 150),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: Text(result.errors.join('\n'), style: const TextStyle(fontSize: FontScale.micro, fontFamily: AppTypography.mono)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child:  Text(
                tr('تأكد من:\n• الميزان متصل بالشبكة\n• عنوان IP والمنفذ صحيح\n• العلامة التجارية مطابقة للميزان'),
                style: const TextStyle(fontSize: FontScale.caption),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child:  Text(tr('حسناً'))),
        ],
      ),
    );
  }
}
