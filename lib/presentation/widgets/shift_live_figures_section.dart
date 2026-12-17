import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import 'shift_recovery_figures_panel.dart';

/// «تفاصيل الوردية» لوردية غير مغلقة (العيب 376، الدفعة C): بدل «ما زالت
/// مفتوحة» وحدها، الرصيد الافتتاحي والمقبوضات والمدفوعات والمتوقع الحيّ،
/// موسومةً «أرقام حية غير نهائية»، وتحذيرٌ ملوّن عند المتوقع السالب.
///
/// الأرقام من [ShiftRecoveryFiguresPanel] أي من `computeShiftDrawerScope`
/// نفسها التي تُرحَّل منها التسوية — لا معادلة ثانية هنا.
class ShiftLiveFiguresSection extends StatelessWidget {
  const ShiftLiveFiguresSection({super.key, required this.shiftId});
  final int shiftId;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '${tr('الوردية ما زالت مفتوحة')} — ${tr('أرقام حية غير نهائية')}',
          key: const Key('shift_live_figures_badge'),
          style: const TextStyle(
            color: AppColors.warning,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      ShiftRecoveryFiguresPanel(shiftId: shiftId),
    ],
  );
}
