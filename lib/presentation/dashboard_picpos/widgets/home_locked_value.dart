// قيمةٌ «مقفلة» لبطاقات الرئيسية: أيقونةُ قفلٍ + «غير متاح». لا رقمَ ولا «••••»
// يوحي بوجود قيمة، ولا فتحَ بكلمة مدير (قرار المالك Q3). المزوِّدُ خلفَها يُرجِع
// `FinanceLocked` دون أن يُنفِّذ أيَّ استعلام، فهذا مجرّدُ عرض.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/readable_colors.dart';
import '../../picpos_shell/picpos_surface.dart';

class HomeLockedValue extends StatelessWidget {
  const HomeLockedValue({super.key, this.on});

  /// الأرضيّةُ التي يُقاس عليها تباينُ النصّ (الافتراضيّ: البطاقة).
  final Color? on;

  @override
  Widget build(BuildContext context) {
    final muted =
        readableOn(context, context.picposMuted, on: on ?? context.picposCard);
    return Tooltip(
      message: tr('لا تملك صلاحية عرض هذه القيمة'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsBold.lock, size: IconScale.compact, color: muted),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              tr('غير متاح'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: FontScale.bodySmall, fontWeight: FontWeight.w700, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}
