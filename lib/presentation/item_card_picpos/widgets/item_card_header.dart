import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../screens/products/widgets/product_edit_dialog.dart';
import '../../widgets/permission_guard.dart' show PermissionMaskedText;
import '../providers/item_card_actions.dart';
import '../providers/item_card_providers.dart';
import 'item_card_common.dart';

/// رأس البطاقة: الصورة (تُغيَّر بصلاحية الصور) والاسمان والكود/التصنيف/العلامة/
/// الوحدة وسعر البيع وشارة المخزون، وزرّ «تعديل كامل» الذي يفتح حوار الصنف.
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
    final meta = [
      '${tr('الكود')}: ${p.code}',
      '${tr('التصنيف')}: ${p.categoryName ?? '—'}',
      '${tr('العلامة التجارية')}: ${(data.brand ?? '').isEmpty ? '—' : data.brand}',
      '${tr('الوحدة')}: ${data.unitName ?? '—'}',
    ].join(' · ');
    return PicPosContentCard(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          InkWell(
            key: const Key('item_header_image'),
            onTap: perms.image ? () => _pickImage(context, ref) : null,
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: muted),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: p.imageData == null
                  ? Icon(PhosphorIconsBold.image, color: muted)
                  : Image.memory(p.imageData!, fit: BoxFit.cover, width: 72, height: 72),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 240, maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trData(p.name), style: Theme.of(context).textTheme.titleLarge),
                if ((data.nameEn ?? '').isNotEmpty)
                  Text(data.nameEn!, style: TextStyle(color: muted)),
                Text(meta, style: TextStyle(color: muted, fontSize: FontScale.compat125)),
              ],
            ),
          ),
          Chip(
            key: const Key('item_header_status'),
            label: Text(st.label, style: TextStyle(color: st.color)),
            side: BorderSide(color: st.color),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${tr('سعر البيع')}: ${money(p.salePrice)}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${tr('التكلفة')}: ', style: TextStyle(color: muted)),
                  PermissionMaskedText(
                    permission: PermissionCodes.productsCostView,
                    text: money(p.costPrice),
                  ),
                ],
              ),
            ],
          ),
          if (perms.edit)
            OutlinedButton.icon(
              key: const Key('item_full_edit'),
              icon: const Icon(PhosphorIconsBold.pencilSimple),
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
      ),
    );
  }
}
