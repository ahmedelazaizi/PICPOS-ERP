import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/edition/edition_features.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../analysis/report_analysis_parts.dart';
import '../grid/report_value_format.dart';

/// معاينة المستند الأصلي فوق التقرير: رأسه وأصنافه وقيوده، بلا تعديل. إغلاقها
/// يعيد المستخدم إلى الصفحة والفلاتر نفسها لأن التقرير لم يُغلق.
Future<void> showReportDocument(
  BuildContext context, {
  required ReportDocumentSource source,
  required String reportId,
  required int documentId,
  required String number,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReportDocumentDialog(
        source: source,
        reportId: reportId,
        documentId: documentId,
        number: number,
      ),
    );

class _ReportDocumentDialog extends StatefulWidget {
  const _ReportDocumentDialog({
    required this.source,
    required this.reportId,
    required this.documentId,
    required this.number,
  });

  final ReportDocumentSource source;
  final String reportId;
  final int documentId;
  final String number;

  @override
  State<_ReportDocumentDialog> createState() => _ReportDocumentDialogState();
}

class _ReportDocumentDialogState extends State<_ReportDocumentDialog> {
  late Future<ReportDocument> _document = _load();

  Future<ReportDocument> _load() =>
      widget.source.open(widget.reportId, widget.documentId);

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.fileText,
        title: tr('مستند {number}', {'number': '\u2066${widget.number}\u2069'}),
        subtitle: tr('للقراءة فقط'),
        width: 900,
        scrollable: false,
        cancelLabel: tr('عودة إلى التقرير'),
        onCancel: () => Navigator.pop(context),
        body: [
          SizedBox(
            height: (MediaQuery.sizeOf(context).height - 230).clamp(240, 540),
            child: ReportFutureView<ReportDocument>(
              future: _document,
              onRetry: () => setState(() => _document = _load()),
              builder: (context, document) => _DocumentBody(document),
            ),
          ),
        ],
      );
}

class _DocumentBody extends StatelessWidget {
  const _DocumentBody(this.document);

  final ReportDocument document;

  @override
  Widget build(BuildContext context) {
    final d = document;
    final format = ReportValueFormat(decimalPlaces: d.decimalPlaces);
    final entries = d.entries;
    return SingleChildScrollView(
      key: const Key('report_document'),
      // مكان شريط التمرير، فلا يغطي عموداً.
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _facts(context, [
            (tr('النوع'), _kind(d)),
            (tr('الرقم'), d.number),
            (tr('التاريخ'), ltrMoment(d.date)),
            if (d.party case final party?)
              (
                d.kind == ReportDocumentKind.sale ? tr('العميل') : tr('المورد'),
                party
              ),
            if (d.branch case final branch?) (tr('الفرع'), branch),
            if (d.warehouse case final warehouse?) (tr('المستودع'), warehouse),
            if (d.user case final user?) (tr('المستخدم'), user),
            if (d.paymentMethod case final method?) (tr('طريقة الدفع'), method),
          ]),
          const SizedBox(height: 8),
          _facts(context, [
            (tr('قبل الضريبة'), format.money(d.beforeTax)),
            (tr('الضريبة'), format.money(d.tax)),
            (tr('الخصم'), format.money(d.discount)),
            (tr('الإجمالي'), '${format.money(d.total)} ${d.currencyCode}'),
            (tr('المدفوع'), format.money(d.paid)),
            if (d.cost case final cost?) (tr('التكلفة'), format.money(cost)),
          ]),
          _heading(context, tr('الأصناف')),
          _lines(format),
          if (editionAllows(EditionFeature.journals)) ...[
            _heading(context, tr('القيود المحاسبية')),
            if (entries == null)
              _hint(context, tr('لا تملك صلاحية عرض القيود المحاسبية'))
            else if (entries.isEmpty)
              _hint(context, tr('لا قيد مرتبط بهذا المستند'))
            else
              for (final e in entries) ..._entry(context, e, format),
          ],
        ],
      ),
    );
  }

  static String _kind(ReportDocument d) => switch (d.kind) {
        ReportDocumentKind.sale when d.isReturn => tr('مرتجع مبيعات'),
        ReportDocumentKind.sale => tr('فاتورة مبيعات'),
        ReportDocumentKind.purchase => tr('فاتورة مشتريات'),
      };

  Widget _lines(ReportValueFormat format) => ReportMiniTable(
        shrink: true,
        columns: [
          ReportMiniColumn(tr('الصنف'), flex: 4, numeric: false),
          ReportMiniColumn(tr('الوحدة'), flex: 2, numeric: false),
          ReportMiniColumn(tr('الكمية'), flex: 2),
          ReportMiniColumn(tr('السعر'), flex: 2),
          ReportMiniColumn(tr('الخصم'), flex: 2),
          ReportMiniColumn(tr('الضريبة'), flex: 2),
          ReportMiniColumn(tr('الإجمالي'), flex: 2),
        ],
        rows: [
          for (final l in document.lines)
            ReportMiniRow([
              l.code == null ? l.product : '${l.product} (${l.code})',
              l.unit ?? ReportValueFormat.empty,
              ReportValueFormat.quantity(l.quantity),
              format.money(l.unitPrice),
              format.money(l.discount),
              format.money(l.tax),
              format.money(l.total),
            ]),
        ],
      );

  List<Widget> _entry(
    BuildContext context,
    ReportDocumentEntry entry,
    ReportValueFormat format,
  ) {
    int sum(int Function(ReportEntryLine) of) =>
        entry.lines.fold(0, (total, l) => total + of(l));
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          [
            '${tr('قيد')} \u2066${entry.number}\u2069',
            ltrMoment(entry.date),
            if (entry.description?.isNotEmpty ?? false) entry.description!,
          ].join(' • '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: FontScale.caption,
            fontWeight: FontWeight.w700,
            color: context.picposMuted,
          ),
        ),
      ),
      ReportMiniTable(
        shrink: true,
        columns: [
          ReportMiniColumn(tr('رقم الحساب'), flex: 2, numeric: false),
          ReportMiniColumn(tr('الحساب'), flex: 5, numeric: false),
          ReportMiniColumn(tr('مدين'), flex: 2),
          ReportMiniColumn(tr('دائن'), flex: 2),
        ],
        rows: [
          for (final l in entry.lines)
            ReportMiniRow([
              l.accountCode,
              l.account,
              l.debit == 0 ? '' : format.money(l.debit),
              l.credit == 0 ? '' : format.money(l.credit),
            ]),
        ],
        total: ReportMiniRow([
          tr('الإجمالي'),
          '',
          format.money(sum((l) => l.debit)),
          format.money(sum((l) => l.credit)),
        ]),
      ),
      const SizedBox(height: 10),
    ];
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: FontScale.body,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
      );

  Widget _hint(BuildContext context, String text) => Text(
        text,
        style: TextStyle(
          fontSize: FontScale.bodySmall,
          fontWeight: FontWeight.w600,
          color: context.picposMuted,
        ),
      );

  Widget _facts(BuildContext context, List<(String, String)> facts) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.picposField,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Wrap(
          spacing: 24,
          runSpacing: 6,
          children: [
            for (final (label, value) in facts)
              Text.rich(
                TextSpan(
                  text: '$label  ',
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w600,
                    color: context.picposMuted,
                  ),
                  children: [
                    TextSpan(
                      text: picposSigned(value),
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}
