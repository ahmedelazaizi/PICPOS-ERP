// لبِناتُ سجلَّي المرتجعات (مبيعاتٍ ومشتريات) — J2 (قرارُ المالك).
//
// السجلّان توأمان في الشكل كسجلّ فواتير البيع وسجلّ المشتريات: شريطُ
// مرشِّحاتٍ (مدىً وبحث) ← جدولٌ بشرائح حالةٍ (الكلّ · مسودة · معتمد · ملغى)
// وصفِّ مجاميع ← شريطُ أفعالٍ للصفّ المختار. بناؤهما مرّتين نسختان تنحرفان
// بأوّل تعديل، فيعيشان هنا عرضاً خالصاً: لا قاعدةَ ولا مزوّد.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../domain/models/return_draft.dart';
import '../picpos_shell/b/picpos_b.dart';
import '../picpos_shell/picpos_data_table.dart';
import '../picpos_shell/picpos_empty_state.dart';
import '../picpos_shell/picpos_filter_strip.dart';
import '../picpos_shell/picpos_surface.dart';
import 'b_panel_actions.dart';
import 'return_draft_support.dart';

final _money = NumberFormat('#,##0.${'0' * AppConstants.decimalPlaces}');
final _dateFmt = DateFormat('yyyy/MM/dd');

String returnRecordMoney(double v) => _money.format(v);
String returnRecordDate(DateTime d) => _dateFmt.format(d);

/// شرائحُ الحالة بترتيبها — `null` = «الكلّ».
const returnRecordStatusChips = <ReturnRecordStatus?>[
  null,
  ReturnRecordStatus.draft,
  ReturnRecordStatus.posted,
  ReturnRecordStatus.cancelled,
  ReturnRecordStatus.rejected,
];

/// شريطُ المرشِّحات — مدىً بتاريخين وبحثٌ بالرقم/الطرف/السبب.
class ReturnRecordsFilterBar extends StatelessWidget {
  const ReturnRecordsFilterBar({
    super.key,
    required this.from,
    required this.to,
    required this.onPickFrom,
    required this.onPickTo,
    required this.searchController,
    required this.onSearchChanged,
    required this.searchHint,
  });

  final DateTime from;
  final DateTime to;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final String searchHint;

  @override
  Widget build(BuildContext context) {
    return PicPosFilterStrip(
      children: [
        PicPosFilterPill(
          key: const Key('return_records_from'),
          icon: PhosphorIconsBold.calendarBlank,
          label: tr('من {p0}', {'p0': _dateFmt.format(from)}),
          tabular: true,
          onTap: onPickFrom,
        ),
        PicPosFilterPill(
          key: const Key('return_records_to'),
          icon: PhosphorIconsBold.calendarCheck,
          label: tr('إلى {p0}', {'p0': _dateFmt.format(to)}),
          tabular: true,
          onTap: onPickTo,
        ),
        SizedBox(
          width: 260,
          child: TextField(
            key: const Key('return_records_search'),
            controller: searchController,
            onChanged: onSearchChanged,
            decoration: InputDecoration(
              isDense: true,
              hintText: searchHint,
              prefixIcon: const Icon(
                PhosphorIconsBold.magnifyingGlass,
                size: IconScale.action,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// جدولُ السجلّ — شرائحُ الحالة تُعَدّ من [rows] كلِّها (بعد المدى والبحث)،
/// والجدولُ يعرض ما يطابق [statusChip] وحدَه.
class ReturnRecordsTable extends StatelessWidget {
  const ReturnRecordsTable({
    super.key,
    required this.title,
    required this.rows,
    required this.statusChip,
    required this.onStatusChip,
    required this.selectedKey,
    required this.onSelect,
    required this.partyLabel,
    this.loading = false,
    this.emptyLabel,
  });

  /// نصُّ الجدول الفارغ — الافتراضيُّ «لا مرتجعاتٍ في هذا المدى».
  final String? emptyLabel;
  final String title;
  final List<ReturnRecordRow> rows;
  final int statusChip;
  final ValueChanged<int> onStatusChip;
  final String? selectedKey;
  final ValueChanged<String?> onSelect;
  final String partyLabel;
  final bool loading;

  /// الصفوفُ المعروضة بعد شريحة الحالة.
  static List<ReturnRecordRow> shownRows(
    List<ReturnRecordRow> rows,
    int statusChip,
  ) {
    final status = returnRecordStatusChips[statusChip];
    return status == null
        ? rows
        : [
            for (final r in rows)
              if (r.status == status) r,
          ];
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, c) => _table(context, c.maxWidth < 700));

  /// [compact] — القائمةُ بجانب اللوحة عند 1100: التاريخُ تحت الرقم، ومجموعُ
  /// الضريبة تحت عمود الطرف. التسويةُ في اللوحة دائماً.
  Widget _table(BuildContext context, bool compact) {
    final shown = shownRows(rows, statusChip);
    final tax = shown.fold<double>(0, (s, r) => s + r.tax);
    final total = shown.fold<double>(0, (s, r) => s + r.total);
    const none = '—';
    return PicPosDataTable(
      minWidth: 440,
      title: title,
      subtitle: loading
          ? tr('جارٍ القراءة…')
          : tr('المعروضُ {p0} مرتجعاً', {'p0': shown.length}),
      chips: [
        for (var i = 0; i < returnRecordStatusChips.length; i++)
          PicPosTableChip(
            label: returnRecordStatusChips[i] == null
                ? tr('الكلّ')
                : returnStatusLabel(returnRecordStatusChips[i]!),
            count: '${shownRows(rows, i).length}',
            onTap: () => onStatusChip(i),
          ),
      ],
      selectedChip: statusChip,
      columns: [
        const PicPosTableColumn('', flex: 0.35),
        PicPosTableColumn(tr('الرقم'), flex: 1.15),
        if (!compact) PicPosTableColumn(tr('التاريخ'), flex: 0.95),
        PicPosTableColumn(tr('الفاتورة الأصل'), flex: 1.1),
        PicPosTableColumn(partyLabel, flex: 1.2),
        if (!compact)
          PicPosTableColumn(
            tr('الضريبة'),
            flex: 0.8,
            align: PicPosCellAlign.end,
          ),
        PicPosTableColumn(
          tr('الإجمالي'),
          flex: 0.95,
          align: PicPosCellAlign.end,
        ),
        PicPosTableColumn(tr('الحالة'), flex: 0.9),
      ],
      totals: [
        '',
        tr('{p0} مرتجع', {'p0': shown.length}),
        if (!compact) '',
        '',
        compact ? '${tr('الضريبة')} ${_money.format(tax)}' : '',
        if (!compact) _money.format(tax),
        _money.format(total),
        '',
      ],
      emptyLabel: emptyLabel ?? tr('لا مرتجعاتٍ في هذا المدى'),
      rows: [
        for (final r in shown)
          PicPosTableRow(
            selected: r.key == selectedKey,
            onTap: () => onSelect(r.key == selectedKey ? null : r.key),
            cells: [
              PicPosRadioCell(
                selected: r.key == selectedKey,
                onSelect: () => onSelect(r.key == selectedKey ? null : r.key),
              ),
              PicPosTextCell(
                r.number,
                bold: true,
                sub: compact ? _dateFmt.format(r.date) : null,
              ),
              if (!compact) PicPosTextCell(_dateFmt.format(r.date)),
              PicPosTextCell(
                r.originalInvoiceNumber ?? none,
                sub: [
                  if (returnInvoiceSourceLabel(r.originalSource) != null)
                    returnInvoiceSourceLabel(r.originalSource)!,
                  r.isFullReturn ? tr('ارتجاعٌ كامل') : tr('ارتجاعٌ جزئيّ'),
                ].join(' · '),
              ),
              PicPosTextCell(r.partyName ?? none, sub: r.reason),
              if (!compact) PicPosTextCell(_money.format(r.tax)),
              PicPosTextCell(_money.format(r.total)),
              PicPosPillCell(
                returnStatusLabel(r.status),
                returnStatusTint(r.status),
              ),
            ],
          ),
      ],
    );
  }
}

/// لوحةُ المرتجع المختار (B1): رقمُه وحالتُه ← أرقامُه وبياناتُه ← أفعالُه
/// ثابتةً أسفلَها. بلا مختارٍ تعرض [emptyTitle].
class ReturnRecordActionBar extends StatelessWidget {
  const ReturnRecordActionBar({
    super.key,
    required this.row,
    required this.actions,
    required this.partyLabel,
    required this.emptyTitle,
  });

  final ReturnRecordRow? row;
  final List<Widget> actions;
  final String partyLabel;
  final String emptyTitle;

  @override
  Widget build(BuildContext context) {
    final r = row;
    if (r == null) {
      return PicPosDetailPanel(
        title: '',
        empty: Center(
          child: PicPosEmptyState(
            icon: PhosphorIconsBold.arrowUUpLeft,
            title: emptyTitle,
          ),
        ),
        children: const [],
      );
    }
    return PicPosDetailPanel(
      key: const Key('return_record_actions'),
      title: '${r.number} · ${returnStatusLabel(r.status)}',
      children: [
        PicPosFigureGrid(
          figures: [
            PicPosFigure(label: tr('الإجمالي'), value: _money.format(r.total)),
            PicPosFigure(label: tr('الضريبة'), value: _money.format(r.tax)),
          ],
        ),
        PicPosLedgerLines(
          lines: [
            PicPosLedgerLine(tr('التاريخ'), _dateFmt.format(r.date)),
            PicPosLedgerLine(
              tr('الفاتورةُ الأصل'),
              r.originalInvoiceNumber ?? '—',
            ),
            PicPosLedgerLine(partyLabel, r.partyName ?? '—'),
            PicPosLedgerLine(
              tr('التسوية'),
              returnSettlementLabel(r.settlement),
            ),
            if ((r.reason ?? '').isNotEmpty)
              PicPosLedgerLine(tr('السبب'), r.reason!),
          ],
        ),
      ],
      actions: [PicPosWideAction(BPanelActions(actions: actions))],
    );
  }
}

/// زرُّ فعلٍ في لوحة المختار.
Widget returnRowActionButton({
  required Key key,
  required IconData icon,
  required String label,
  required VoidCallback? onPressed,
  Color? tint,
}) => OutlinedButton.icon(
  key: key,
  onPressed: onPressed,
  icon: Icon(icon, size: 15, color: onPressed == null ? null : tint),
  label: Text(label),
);

/// حقلُ «تسمية: قيمة» في حوار عرض المرتجع.
class ReturnRecordField extends StatelessWidget {
  const ReturnRecordField(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 170,
          child: Text(
            label,
            style: TextStyle(color: context.picposMuted, fontSize: FontScale.bodySmall),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// حقولُ صفّ السجلّ المشتركة في حوار العرض.
List<Widget> returnRecordFields(
  ReturnRecordRow r, {
  required String partyLabel,
}) => [
  ReturnRecordField(tr('الرقم'), r.number),
  ReturnRecordField(tr('الحالة'), returnStatusLabel(r.status)),
  ReturnRecordField(tr('التاريخ'), _dateFmt.format(r.date)),
  ReturnRecordField(tr('الفاتورةُ الأصل'), r.originalInvoiceNumber ?? '—'),
  ReturnRecordField(partyLabel, r.partyName ?? '—'),
  ReturnRecordField(tr('التسوية'), returnSettlementLabel(r.settlement)),
  ReturnRecordField(tr('الضريبة'), _money.format(r.tax)),
  ReturnRecordField(tr('الإجمالي'), _money.format(r.total)),
  if ((r.reason ?? '').isNotEmpty) ReturnRecordField(tr('السبب'), r.reason!),
];
String? returnInvoiceSourceLabel(String? source) => switch (source) {
  'm1_pos' => tr('هاتف الكاشير'),
  'desktop' => tr('كاشير المكتب'),
  'cloud_rep' => tr('مندوب'),
  null => null,
  _ => tr('غير محدد'),
};
