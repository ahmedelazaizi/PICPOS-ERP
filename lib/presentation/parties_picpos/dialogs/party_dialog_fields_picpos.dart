// حقولُ حوار الطرف (`add_party_dialog_picpos.dart`) المستخرَجةُ إلى ملفٍّ
// مستقلٍّ كي لا يكبر الحوارُ فوق سقف الحجم: «الرقم الضريبي» (جديد) و«مركز
// التكلفة» (منقولٌ حرفيّاً من الحوار بلا أيّ تبدّل في السلوك).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/edition/edition_features.dart';
import '../../../data/providers/providers.dart';

/// الرقمُ الضريبيّ المحفوظ: قصُّ المسافات وحدَه، وفارغٌ ⇒ `null`.
///
/// ⚠️ لا تحقّقَ من الصيغة عمداً — صيغةُ الرقم الضريبيّ الأردنيّ لم يؤكّدها
/// المالك بعد (سؤالٌ مفتوحٌ في صندوق القائد). فالقيمةُ تُحفَظ كما كُتبت.
String? normalizePartyTaxId(String raw) {
  final t = raw.trim();
  return t.isEmpty ? null : t;
}

/// حقلُ «الرقم الضريبي» — اختياريٌّ للعميل والمورد، يُحفَظ في `parties.taxId`.
class PartyTaxIdField extends StatelessWidget {
  const PartyTaxIdField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: tr('الرقم الضريبي'),
          prefixIcon: const Icon(PhosphorIconsBold.receipt),
          helperText: tr('اختياري'),
        ),
      );
}

/// مركزُ التكلفة يُرسم دائماً بخيار «— بدون —» ليتركه المسؤولُ فارغاً
/// **عن قصد** لا أن يرثَ فراغاً بصمت.
class PartyCostCenterField extends ConsumerWidget {
  const PartyCostCenterField({
    super.key,
    required this.selectedId,
    required this.onChanged,
  });

  final int? selectedId;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!editionAllows(EditionFeature.costCenters)) return const SizedBox.shrink();
    final accountingRepo = ref.watch(accountingRepositoryProvider);
    return FutureBuilder<List<CostCenter>>(
      future: accountingRepo.getActiveCostCenters(),
      builder: (context, snap) {
        final ccList = snap.data ?? const <CostCenter>[];
        return DropdownButtonFormField<int?>(
          initialValue: selectedId,
          decoration: InputDecoration(
            labelText: tr('مركز التكلفة (اختياري)'),
            prefixIcon: const Icon(PhosphorIconsBold.treeStructure),
          ),
          items: [
            DropdownMenuItem<int?>(
              value: null,
              child: Text(tr('— بدون —')),
            ),
            ...ccList.map(
              (cc) => DropdownMenuItem<int?>(
                value: cc.id,
                child: Text(trData(cc.name)),
              ),
            ),
          ],
          onChanged: onChanged,
        );
      },
    );
  }
}
