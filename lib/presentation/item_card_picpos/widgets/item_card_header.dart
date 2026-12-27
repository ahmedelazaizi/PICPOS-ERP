import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../screens/products/widgets/product_edit_dialog.dart';
import '../../widgets/permission_guard.dart' show PermissionMaskedText;
import '../providers/item_card_actions.dart';
import '../providers/item_card_providers.dart';
import 'item_card_common.dart';
import 'item_overview_tab.dart';

/// عمودُ ملخّص البطاقة: الصورة (تُغيَّر بصلاحية الصور) والاسمان والكود/التصنيف/
/// العلامة/الوحدة وشارة المخزون وسعر البيع والتكلفة ومستوى المخزون، وزرّ «تعديل
/// كامل» الذي يفتح حوار الصنف.
class ItemCardHeader extends ConsumerWidget {
  const ItemCardHeader({super.key, required this.data});

  final ItemCardData data;

  Future<void> _pickImage(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.pickFiles(type: FileType.image, withData: true);
    final bytes = result?.files.first.bytes;
    if (bytes == null) return;
    final err = await ref
        .read(itemCardActionsProvider)
        .saveCore(data.product, imageData: bytes);
    if (context.mounted) showSaveResult(context, err);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = data.product;
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    final st = stockStatus(
      context,
      data.stockTotal,
      p.minStock,
      reorderPoint: data.reorderPoint,
    );
    final muted = context.picposMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: InkWell(
            key: const Key('item_header_image'),
            onTap: perms.image ? () => _pickImage(context, ref) : null,
            child: Container(
              width: 96,
              height: 96,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: muted),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: p.imageData == null
                  ? Icon(PhosphorIconsBold.image, color: muted)
                  : Image.memory(p.imageData!, fit: BoxFit.cover, width: 96, height: 96),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          trData(p.name),
          style: TextStyle(
            fontSize: FontScale.title,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
        if ((data.nameEn ?? '').isNotEmpty)
          Text(data.nameEn!, style: TextStyle(color: muted)),
        const SizedBox(height: 6),
        PicPosLedgerLines(
          lines: [
            PicPosLedgerLine(tr('الكود'), p.code),
            PicPosLedgerLine(tr('التصنيف'), p.categoryName ?? '—'),
            PicPosLedgerLine(
              tr('العلامة التجارية'),
              (data.brand ?? '').isEmpty ? '—' : data.brand!,
            ),
            PicPosLedgerLine(tr('الوحدة'), data.unitName ?? '—'),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PicPosPill(
            st.label,
            key: const Key('item_header_status'),
            tone: st.tone,
          ),
        ),
        // فوقَ الأرقام لا تحتَها: يبقى ظاهراً عند ٧٦٨ بلا تمرير.
        if (perms.edit) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('item_full_edit'),
            icon: const Icon(PhosphorIconsBold.pencilSimple, size: IconScale.compact),
            label: Text(tr('تعديل كامل')),
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => ProductEditDialog(product: p),
              );
              ref.invalidate(itemCardDataProvider(p.id));
            },
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '${tr('سعر البيع')}: ${money(p.salePrice)}',
          style: TextStyle(
            fontSize: FontScale.title,
            color: context.picposBrandInk,
            fontWeight: FontWeight.w800,
          ),
        ),
        Row(
          children: [
            Text('${tr('التكلفة')}: ', style: TextStyle(color: muted)),
            Flexible(
              child: PermissionMaskedText(
                permission: PermissionCodes.productsCostView,
                text: money(p.costPrice),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ItemStockLevelCard(data: data),
      ],
    );
  }
}
