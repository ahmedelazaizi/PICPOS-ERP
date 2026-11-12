// جدولا «الأداء المالي»: «آخر مستندات المبيعات» و«الحركات والمتابعة المالية».
//
// الصفوفُ ساكنةٌ عن قصد (قرارُ المالك Q12: لا فتحَ للمستندات من هنا). ولا يظهر
// إلا ما يلزم العرض: الرقم · التاريخ · النوع · الطرف · الفرع · المبلغ.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/finance_dashboard_providers.dart';
import '../../domain/models/finance_dashboard_rows.dart';
import '../picpos_shell/picpos_data_table.dart';
import 'finance_format.dart';
import 'finance_section.dart';

String _joinNonEmpty(Iterable<String> parts) =>
    parts.where((p) => p.isNotEmpty).join(' · ');

class FinanceSalesDocsTable extends ConsumerWidget {
  const FinanceSalesDocsTable({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = tr('آخر مستندات المبيعات');
    final limit = ref.watch(financeSalesLimitProvider);
    return FinanceAsync<List<FinanceSalesDocRow>>(
      value: ref.watch(financeSalesDocsProvider),
      onRetry: () => ref.invalidate(financeSalesDocsProvider),
      height: 200,
      frame: (state) => FinanceCard(
        title: title,
        icon: PhosphorIconsBold.receipt,
        child: state,
      ),
      builder: (rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicPosDataTable(
            title: title,
            minWidth: 520,
            emptyLabel: tr('لا حركات في الفترة المحددة'),
            columns: [
              PicPosTableColumn(tr('المستند / العميل'), flex: 2.2),
              PicPosTableColumn(tr('التاريخ'), flex: 1.3),
              PicPosTableColumn(tr('النوع والمصدر'), flex: 1.5),
              PicPosTableColumn(
                tr('المبلغ'),
                flex: 1.2,
                align: PicPosCellAlign.end,
              ),
            ],
            rows: [
              for (final r in rows.take(limit))
                PicPosTableRow(
                  cells: [
                    PicPosTextCell(
                      r.number,
                      sub: _joinNonEmpty([
                        trData(r.customer),
                        trData(r.branch),
                      ]),
                    ),
                    PicPosTextCell(fmtDate(r.date)),
                    PicPosPillCell(
                      r.isReturn ? tr('مرتجع مبيعات') : tr('فاتورة مبيعات'),
                      finReadable(
                        context,
                        r.isReturn ? AppColors.error : AppColors.success,
                        chip: true,
                      ),
                    ),
                    PicPosTextCell(fmtAmount(r.amount)),
                  ],
                ),
            ],
          ),
          if (limit < 50 && rows.length > limit)
            TextButton(
              onPressed: ref.read(financeSalesLimitProvider.notifier).expand,
              child: Text(tr('عرض الكل')),
            ),
        ],
      ),
    );
  }
}

class FinanceMovementsTable extends ConsumerWidget {
  const FinanceMovementsTable({super.key});

  static const _kinds = FinanceMovementKind.values;

  static String _label(FinanceMovementKind k) => switch (k) {
    FinanceMovementKind.receipt => tr('سند قبض'),
    FinanceMovementKind.payment => tr('سند صرف'),
    FinanceMovementKind.transfer => tr('تحويل'),
    FinanceMovementKind.journal => tr('قيد يومية'),
  };

  static Color _tint(FinanceMovementKind k) => switch (k) {
    FinanceMovementKind.receipt => AppColors.success,
    FinanceMovementKind.payment => AppColors.error,
    FinanceMovementKind.transfer => AppColors.info,
    FinanceMovementKind.journal => AppColors.primary,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = tr('الحركات والمتابعة المالية');
    final limit = ref.watch(financeMovementLimitProvider);
    final selected = ref.watch(financeMovementKindProvider);
    final select = ref.read(financeMovementKindProvider.notifier).select;
    return FinanceAsync<List<FinanceMovementRow>>(
      value: ref.watch(financeMovementsProvider),
      onRetry: () => ref.invalidate(financeMovementsProvider),
      height: 220,
      frame: (state) => FinanceCard(
        title: title,
        icon: PhosphorIconsBold.arrowsLeftRight,
        child: state,
      ),
      builder: (rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicPosDataTable(
            title: title,
            emptyLabel: tr('لا حركات في الفترة المحددة'),
            // شرائحُ نوع الحركة (الفترةُ والفرعُ يُورَثان من شريط الفلاتر).
            chips: [
              PicPosTableChip(
                label: tr('كل الأنواع'),
                count: '',
                onTap: () => select(null),
              ),
              for (final k in _kinds)
                PicPosTableChip(
                  label: _label(k),
                  count: '',
                  onTap: () => select(k),
                ),
            ],
            selectedChip: selected == null ? 0 : _kinds.indexOf(selected) + 1,
            columns: [
              PicPosTableColumn(tr('نوع الحركة'), flex: 1.3),
              PicPosTableColumn(tr('المستند'), flex: 1.4),
              PicPosTableColumn(tr('التاريخ'), flex: 1.2),
              PicPosTableColumn(tr('الطرف'), flex: 1.6),
              PicPosTableColumn(tr('الفرع'), flex: 1.4),
              PicPosTableColumn(
                tr('المبلغ'),
                flex: 1.3,
                align: PicPosCellAlign.end,
              ),
            ],
            rows: [
              for (final r in rows.take(limit))
                PicPosTableRow(
                  cells: [
                    PicPosPillCell(
                      _label(r.kind),
                      finReadable(context, _tint(r.kind), chip: true),
                    ),
                    PicPosTextCell(r.number),
                    PicPosTextCell(fmtDate(r.date)),
                    PicPosTextCell(trData(r.party)),
                    PicPosTextCell(trData(r.branch)),
                    // الاتّجاهُ بإشارةٍ نصّيّة لا لونٍ: سهمُ PicPosTrendCell بلونٍ ثابتٍ لا يبلغ التباين.
                    PicPosTextCell(
                      '${r.amount < 0 ? '−' : '+'}${fmtAmount(r.amount.abs())}',
                    ),
                  ],
                ),
            ],
          ),
          if (limit < 200 && rows.length > limit)
            TextButton(
              onPressed: ref.read(financeMovementLimitProvider.notifier).more,
              child: Text(tr('عرض المزيد')),
            ),
        ],
      ),
    );
  }
}
