import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../data/providers/providers.dart';
import '../../../domain/repositories/restaurant_repository.dart';
import 'split_bill_persons_dialog.dart';
import 'split_table_dialog.dart';

export 'split_table_dialog.dart';

/// مدخلُ «تقسيم الفاتورة»: يختار الكاشيرُ بين التوزيع على الأشخاص بالأصناف
/// والكميّات (فاتورةٌ حقيقيّةٌ لكلّ شخص) والتقسيمِ السريع القديم (بالتساوي /
/// بمبلغ / بأصنافٍ كاملة). يُرجِع `true` إن تمّ تقسيمٌ، كما يفعل
/// [SplitTableDialog] — فالمستدعي لا يتغيّر.
class SplitEntryDialog extends StatelessWidget {
  const SplitEntryDialog({
    super.key,
    required this.sourceTable,
    required this.restaurantRepo,
  });

  final RestaurantTable sourceTable;
  final IRestaurantRepository restaurantRepo;

  Future<void> _open(BuildContext context, Widget dialog) async {
    final r = await showDialog<bool>(context: context, builder: (_) => dialog);
    if (context.mounted) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('تقسيم الفاتورة')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const Key('split_entry_persons'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56)),
                onPressed: () => _open(
                    context,
                    SplitBillPersonsDialog(
                        sourceTable: sourceTable,
                        restaurantRepo: restaurantRepo)),
                icon: const Icon(PhosphorIconsBold.usersThree),
                label: Text(tr('توزيع الأصناف على الأشخاص (فاتورةٌ لكلّ شخص)')),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('split_entry_quick'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56)),
                onPressed: () => _open(
                    context,
                    SplitTableDialog(
                        sourceTable: sourceTable,
                        restaurantRepo: restaurantRepo)),
                icon: const Icon(PhosphorIconsBold.columns),
                label: Text(tr('تقسيم سريع: بالتساوي / بمبلغ')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء'))),
        ],
      ),
    );
  }
}
