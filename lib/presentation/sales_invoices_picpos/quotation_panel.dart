// عروضُ الأسعار بالتصميم B (B1): سطرُ القائمة ولوحةُ العرض المختار. عرضٌ
// وأفعالٌ فقط: كلُّ فعلٍ نداءُ التبويب نفسُه الذي كان في حوار التفاصيل، بشرطه.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/utils/time_display.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/number_utils.dart';
import '../../data/providers/providers.dart';
import '../../domain/entities/quotation_entity.dart';
import '../picpos_shell/b/picpos_b.dart';
import '../picpos_shell/picpos_surface.dart';
import '../shared_widgets/b_panel_actions.dart';

Widget _statusPill(String status) => status == 'converted'
    ? PicPosPill(tr('محول'), tone: PicPosTone.ok)
    : PicPosPill(tr('مسودة'), tone: PicPosTone.warn);

/// سطرُ عرض سعر: رقمُه وحالتُه، عميلُه وتاريخُه، وإجماليُّه.
class QuotationRow extends StatelessWidget {
  const QuotationRow({
    super.key,
    required this.quotation,
    required this.selected,
    required this.onTap,
  });

  final QuotationEntity quotation;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? context.picposSel : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            key: Key('quotation_row_${quotation.id}'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: selected ? AppColors.primary : Colors.transparent,
                  width: 3,
                ),
                bottom: BorderSide(color: context.picposHairline),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        quotation.quotationNumber,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FontScale.bodySmall,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${quotation.customerName ?? tr('عميل نقدي')} · '
                        '${formatDateClock(quotation.quotationDate)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.caption,
                          color: context.picposMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _statusPill(quotation.status),
                const SizedBox(width: 12),
                Text(
                  NumberUtils.formatCurrency(quotation.total),
                  style: const TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// لوحةُ العرض المختار: تقرأ تفاصيلَه مرّةً (بمهلة ١٠ ثوانٍ كالحوار).
class QuotationPanel extends ConsumerStatefulWidget {
  const QuotationPanel({
    super.key,
    required this.quotationId,
    required this.number,
    required this.onPrint,
    required this.onDelete,
    this.onEdit,
    this.onConvert,
  });

  final int quotationId;
  final String number;
  final void Function(QuotationEntity) onPrint;
  final void Function(QuotationEntity) onDelete;
  final void Function(QuotationEntity)? onEdit;
  final void Function(QuotationEntity)? onConvert;

  @override
  ConsumerState<QuotationPanel> createState() => _QuotationPanelState();
}

class _QuotationPanelState extends ConsumerState<QuotationPanel> {
  late final Future<QuotationEntity?> _details = ref
      .read(quotationsRepositoryProvider)
      .getQuotationWithDetails(widget.quotationId)
      .timeout(const Duration(seconds: 10));

  @override
  Widget build(BuildContext context) => FutureBuilder<QuotationEntity?>(
        future: _details,
        builder: (context, snap) {
          final title = tr('عرض سعر #{p0}', {'p0': widget.number});
          if (snap.connectionState != ConnectionState.done) {
            return PicPosDetailPanel(
              title: title,
              children: const [PicPosSkeleton(rows: 4)],
            );
          }
          final loaded = snap.data;
          if (loaded == null) {
            return PicPosDetailPanel(
              title: title,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    snap.error is TimeoutException
                        ? tr('انتهت مهلة تحميل تفاصيل العرض — تأكد من الاتصال بالسيرفر')
                        : tr('فشل في تحميل تفاصيل العرض'),
                  ),
                ),
              ],
            );
          }
          return _panel(title, loaded);
        },
      );

  Widget _panel(String title, QuotationEntity loaded) {
    final draft = loaded.status == 'draft';
    return PicPosDetailPanel(
      title: title,
      subtitle: loaded.customerName ?? tr('نقدي'),
      tags: [_statusPill(loaded.status)],
      children: [
        PicPosFigureGrid(figures: [
          PicPosFigure(
            label: tr('الإجمالي'),
            value: NumberUtils.formatCurrency(loaded.total),
          ),
        ]),
        const SizedBox(height: 8),
        Text(tr('بواسطة: {p0}', {'p0': loaded.userName})),
        Text(tr('التاريخ: {p0}', {
          'p0': DateFormat('yyyy-MM-dd').format(loaded.quotationDate),
        })),
        const Divider(),
        for (final item in loaded.items)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(item.productName ?? tr('صنف غير معروف')),
            subtitle: Text(
              '${item.quantity} x ${NumberUtils.formatCurrency(item.unitPrice)}',
            ),
            trailing: Text(NumberUtils.formatCurrency(item.total)),
          ),
      ],
      actions: [
        PicPosWideAction(BPanelActions(actions: [
          if (widget.onConvert != null && draft)
            PicPosWideAction(FilledButton.icon(
              key: const Key('quotation_convert'),
              onPressed: () => widget.onConvert!(loaded),
              icon: const Icon(PhosphorIconsBold.shoppingCart,
                  size: IconScale.small),
              label: Text(tr('تحويل إلى فاتورة')),
            )),
          OutlinedButton.icon(
            key: const Key('quotation_print'),
            onPressed: () => widget.onPrint(loaded),
            icon: const Icon(PhosphorIconsBold.printer, size: IconScale.small),
            label: Text(tr('طباعة')),
          ),
          if (widget.onEdit != null && draft)
            OutlinedButton.icon(
              key: const Key('quotation_edit'),
              onPressed: () => widget.onEdit!(loaded),
              icon: const Icon(PhosphorIconsBold.pencilSimple,
                  size: IconScale.small),
              label: Text(tr('تعديل')),
            ),
          if (draft)
            PicPosWideAction(OutlinedButton.icon(
              key: const Key('quotation_delete'),
              style: PicPosButtonStyles.dangerOutlined(context),
              onPressed: () => widget.onDelete(loaded),
              icon: const Icon(PhosphorIconsBold.trash, size: IconScale.small),
              label: Text(tr('حذف')),
            )),
        ])),
      ],
    );
  }
}