// اختيارُ الوردية المغلقة للخيار (د) في حوار عكس المرتجع (تصميم §2.2): الورديات
// المغلقة التي تضمّ وقتَ المرتجع ولها قيدُ `shift_close` فائضُه المتبقّي في حساب
// الفائض يغطّي مبلغَ الصرف، مع افتتاحها ومتوقّعها ومعدودها (ارتباطُها بالدرج).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/return_reversal_providers.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../shared_widgets/return_records_view.dart' show returnRecordMoney;

class ReturnReversalShiftPicker extends ConsumerWidget {
  const ReturnReversalShiftPicker({
    super.key,
    required this.keyOf,
    required this.value,
    required this.onChanged,
  });

  final ReturnReversalKey keyOf;
  final int? value;
  final ValueChanged<int?>? onChanged;

  static String _money(double? v) => v == null ? '—' : returnRecordMoney(v);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(returnReversalShiftsProvider(keyOf));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: PicPosDialogField(
        label: tr('الوردية المغلقة المرتبطة'),
        required: true,
        boxed: false,
        child: async.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text(
            key: const Key('return_reversal_shift_error'),
            '$e',
            style: const TextStyle(fontSize: FontScale.caption),
          ),
          data: (choices) {
            if (choices.shifts.isEmpty) {
              return Text(
                key: const Key('return_reversal_shift_none'),
                tr('لا توجد وردية مغلقة فائضها المتبقّي يغطّي المبلغ'),
                style: const TextStyle(fontSize: FontScale.caption),
              );
            }
            return DropdownButtonFormField<int>(
              key: const Key('return_reversal_shift'),
              isExpanded: true,
              initialValue: value,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              hint: Text(tr('اختر الوردية')),
              items: [
                for (final s in choices.shifts)
                  DropdownMenuItem(
                    value: s.shiftId,
                    child: Text(
                      tr(
                        'وردية #{p0} — قيد {p1} — فائض متبقٍّ {p2} — افتتاح {p3} · متوقع {p4} · معدود {p5}',
                        {
                          'p0': s.shiftId,
                          'p1': s.closeEntryNumber,
                          'p2': _money(s.remainingSurplus),
                          'p3': _money(s.openingBalance),
                          'p4': _money(s.expectedCash),
                          'p5': _money(s.actualCash),
                        },
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: onChanged,
            );
          },
        ),
      ),
    );
  }
}
