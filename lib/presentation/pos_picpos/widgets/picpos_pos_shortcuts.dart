import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;

import '../../../domain/models/pos_button_visibility.dart';
import '../../pos/services/pos_shortcut_visibility.dart';

/// الخريطة القانونية لاختصارات نقطة بيع PicPos: المفتاح → معناه.
///
/// الجدولُ من القسم ١٦ في وثيقة التصميم المعتمدة. تغيَّر معه مفتاحان عن السابق:
/// F6 صار «تعليق» (كان تعديلَ السطر) وF8 صار «خصم» (كان حذفَ السطر)؛ والتعديلُ
/// صار Enter والحذفُ Delete. وEsc لم يعد يمسح الفاتورة.
///
/// `_PicPosPosScreenState._keyActions()` فيها `assert` يقارن مفاتيحَه بهذه
/// الخريطة: مفتاحٌ يُضاف في مكانٍ ويُنسى في الآخر يفشل صراحةً عند أوّل ضغطة.
///
/// `final` لا `const`: `LogicalKeyboardKey` يعيد تعريف `==`/`hashCode`، وDart
/// يمنعه مفتاحاً في خريطةٍ ثابتة.
Map<LogicalKeyboardKey, String> get picposShortcutLabels => <LogicalKeyboardKey, String>{
  LogicalKeyboardKey.f1: tr('بحث'),
  LogicalKeyboardKey.f2: tr('حفظ'),
  LogicalKeyboardKey.f3: tr('الفاتورة السابقة'),
  LogicalKeyboardKey.f4: tr('دفع (حفظ + طباعة + درج)'),
  LogicalKeyboardKey.f5: tr('إدارة العميل'),
  LogicalKeyboardKey.f6: tr('تعليق الفاتورة'),
  LogicalKeyboardKey.f7: tr('الفواتير المعلقة'),
  LogicalKeyboardKey.f8: tr('خصم الفاتورة'),
  LogicalKeyboardKey.f9: tr('استعلام السعر'),
  LogicalKeyboardKey.f10: tr('مرتجع سريع'),
  LogicalKeyboardKey.enter: tr('تعديل السطر المحدَّد'),
  LogicalKeyboardKey.delete: tr('حذف السطر المحدَّد'),
  LogicalKeyboardKey.escape: tr('إغلاق النافذة أو الخروج من وضع المرتجع'),
  LogicalKeyboardKey.arrowDown: tr('السطر التالي'),
  LogicalKeyboardKey.arrowUp: tr('السطر السابق'),
};

/// الاختصاراتُ المركّبة — تُعالَج بالمفتاح **الفيزيائيّ** كي تعمل على لوحة
/// المفاتيح العربية.
Map<String, String> get picposComboLabels => <String, String>{
  'Alt+V': tr('سند مالي'),
  'Ctrl+Z': tr('التراجع عن حذف سطر'),
};

/// الاختصاراتُ المرتبطة بزرٍّ قابلٍ للإخفاء — مخفيٌّ ⇒ المفتاحُ لا يعمل.
final Map<LogicalKeyboardKey, PosButton> picposShortcutButtons = {
  LogicalKeyboardKey.f2: PosButton.saveOnly,
  LogicalKeyboardKey.f3: PosButton.lastInvoice,
  LogicalKeyboardKey.f5: PosButton.customer,
  LogicalKeyboardKey.f6: PosButton.hold,
  LogicalKeyboardKey.f7: PosButton.hold,
  LogicalKeyboardKey.f8: PosButton.discount,
  LogicalKeyboardKey.f10: PosButton.quickReturn,
};

bool picposShortcutAllowed(WidgetRef ref, LogicalKeyboardKey key) =>
    isShortcutEnabledFor(ref, picposShortcutButtons, key);

void watchPicposShortcuts(WidgetRef ref) =>
    watchShortcutButtons(ref, picposShortcutButtons);

/// قائمةُ الاختصارات للكاشير (من «الحوارات»).
Future<void> showPicposShortcutsDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final rows = <(String, String)>[
          for (final e in picposShortcutLabels.entries)
            (e.key.keyLabel, e.value),
          for (final e in picposComboLabels.entries) (e.key, e.value),
        ];
        return AlertDialog(
          title: Text(tr('اختصارات لوحة المفاتيح')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final (key, label) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 110,
                            child: Text(
                              key,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Expanded(child: Text(label)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('إغلاق')),
            ),
          ],
        );
      },
    );
