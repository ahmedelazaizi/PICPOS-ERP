// عرضُ تفاصيل مرتجع المبيعات — «عرض المرتجع».
//
// يعرض: الرقم والحالة والتاريخ ونوعَ المرتجع، الفاتورةَ المرتبطة، طريقةَ
// الاسترداد، البنودَ والمبالغ، القيودَ المحاسبيّة المرتبطة، وسجلَّ الإلغاء
// (من سجلّ النشاط، مع السبب). عرضٌ فقط: لا يكتب شيئاً.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/edition/edition_features.dart';
import '../../core/i18n/tr.dart';
import '../../data/providers/sales_return_details_providers.dart';
import '../../domain/models/return_draft.dart';
import '../../domain/models/sales_return_details.dart';
import '../picpos_shell/picpos_dialog.dart';
import 'return_draft_support.dart';
import 'return_records_view.dart';

String returnTypeLabel(ReturnRecordType t) => switch (t) {
  ReturnRecordType.withInvoice => tr('بفاتورة'),
  ReturnRecordType.quick => tr('سريع'),
  ReturnRecordType.noInvoice => tr('بلا فاتورة'),
};

/// يفتح حوارَ التفاصيل لصفّ سجلّ.
Future<void> showSalesReturnDetailsDialog(
  BuildContext context,
  ReturnRecordRow row,
) => showDialog<void>(
  context: context,
  builder: (ctx) => PicPosDialog(
    title: tr('مرتجع مبيعات {p0}', {'p0': row.number}),
    subtitle: returnRecordDate(row.date),
    icon: PhosphorIconsBold.arrowUUpLeft,
    width: 640,
    cancelLabel: tr('إغلاق'),
    body: [SalesReturnDetailsBody(row: row)],
  ),
);

/// يفتح أحدثَ مرتجعٍ مرحَّلٍ لفاتورةٍ (بعد حفظ مرتجعٍ مثلاً) — `false` إن لم
/// يوجد.
Future<bool> showLatestSalesReturnForInvoice(
  BuildContext context,
  WidgetRef ref,
  int originalInvoiceId,
) async {
  final entries = await ref.read(
    salesReturnsForInvoiceProvider(originalInvoiceId).future,
  );
  if (!context.mounted || entries.isEmpty) return false;
  final posted = entries
      .where((e) => e.row.status == ReturnRecordStatus.posted)
      .toList();
  final row = (posted.isNotEmpty ? posted.first : entries.first).row;
  await showSalesReturnDetailsDialog(context, row);
  return true;
}

class SalesReturnDetailsBody extends ConsumerWidget {
  const SalesReturnDetailsBody({super.key, required this.row});

  final ReturnRecordRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      salesReturnDetailsProvider(SalesReturnDetailsKey.of(row)),
    );
    final lookups = ref.watch(returnRecordLookupsProvider).asData?.value;
    final details = async.asData?.value ?? const SalesReturnDetails();
    final user = row.userId == null ? null : lookups?.users[row.userId];
    final branch = row.branchId == null ? null : lookups?.branches[row.branchId];
    return Column(
      key: const Key('return_document_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...returnRecordFields(row, partyLabel: tr('العميل')),
        if (row.originalInvoiceNumber != null &&
            returnInvoiceSourceLabel(row.originalSource) != null)
          ReturnRecordField(
            tr('مصدر الفاتورة الأصل'),
            returnInvoiceSourceLabel(row.originalSource)!,
          ),
        ReturnRecordField(tr('نوع المرتجع'), returnTypeLabel(row.returnType)),
        ReturnRecordField(
          tr('طريقة الاسترداد'),
          returnSettlementLabel(row.settlement),
        ),
        if (user != null) ReturnRecordField(tr('المستخدم'), user),
        if (branch != null) ReturnRecordField(tr('الفرع'), branch),
        if (async.isLoading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (details.items.isNotEmpty) ...[
          const Divider(height: 20),
          Text(
            tr('البنود المرتجعة'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Column(
            key: const Key('return_details_items'),
            children: [
              for (final i in details.items)
                ReturnRecordField(
                  i.name,
                  '${i.quantity} × ${returnRecordMoney(i.unitAmount)} = '
                  '${returnRecordMoney(i.quantity * i.unitAmount)}',
                ),
            ],
          ),
        ],
        if (details.journalEntries.isNotEmpty && editionAllows(EditionFeature.journals)) ...[
          const Divider(height: 20),
          Text(
            tr('القيود المحاسبية المرتبطة'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Column(
            key: const Key('return_details_journal'),
            children: [
              for (final j in details.journalEntries)
                ReturnRecordField(
                  j.isCancellation ? tr('قيد عكسيّ (إلغاء)') : tr('قيد المرتجع'),
                  '${j.number} · ${returnRecordDate(j.date)}',
                ),
            ],
          ),
        ],
        if (details.cancelHistory.isNotEmpty) ...[
          const Divider(height: 20),
          Text(
            tr('سجلّ الإلغاء'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Column(
            key: const Key('return_details_cancel_history'),
            children: [
              for (final c in details.cancelHistory)
                ReturnRecordField(
                  '${returnRecordDate(c.at)} · ${c.userName}',
                  c.description,
                ),
            ],
          ),
        ],
      ],
    );
  }
}
