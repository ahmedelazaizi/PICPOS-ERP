// نموذجٌ مملوءٌ لكلّ نمط تخطيط (B1–B13) من مكوّناته المشتركة — يستعمله اختبارُ
// الفيضان ومعرضُ اللقطات معاً، وهو مثالُ الاستعمال الحيّ لعمّال الشاشات.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/presentation/picpos_shell/b/picpos_b.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_data_table.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_screen_scaffold.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

final designBDemos = <String, Widget Function()>{
  'B1_split': () => _page('الأصناف', _split()),
  'B2_table': () => _page('العملاء', _fullTable()),
  'B3_filters': () => _page('أرصدة المخزون', _filters()),
  'B4_document': () => _page('فاتورة مبيعات', _document(), document: true),
  'B5_form': () => _page('سند قبض', _form()),
  'B6_groups': () => _page('الخزينة', _groups()),
  'B7_report': () => _page('كشف المبيعات', _report()),
  'B8_settings': () => _page('الإعدادات', _settings()),
  'B9_master': () => _page('وحدات القياس', _master()),
  'B10_tree': () => _page('التصنيفات', _tree()),
  'B11_board': () => _page('المطبخ', _board()),
  'B12_editor': () => _page('محرّر القالب', _editor()),
  'B13_blocking': _blocking,
};

Widget _page(String title, Widget body, {bool document = false}) =>
    PicPosScreenScaffold(
      title: title,
      subtitle: 'وصفٌ مختصرٌ للشاشة',
      icon: PhosphorIconsBold.package,
      documentHeader: document,
      headerActions: [
        OutlinedButton(onPressed: () {}, child: const Text('تصدير')),
        const SizedBox(width: 8),
        FilledButton(onPressed: () {}, child: const Text('إضافة صنف')),
      ],
      body: body,
    );

PicPosDataTable demoTable({int rows = 24}) => PicPosDataTable(
  title: 'قائمة الأصناف',
  minWidth: 460,
  columns: const [
    PicPosTableColumn('الصنف', flex: 3),
    PicPosTableColumn('الحالة'),
    PicPosTableColumn('الرصيد', align: PicPosCellAlign.end),
    PicPosTableColumn('السعر', align: PicPosCellAlign.end),
  ],
  rows: [
    for (var i = 0; i < rows; i++)
      PicPosTableRow(
        selected: i == 1,
        onTap: () {},
        cells: [
          PicPosTextCell('أرز بسمتي طويل الحبة ${i + 1}', sub: 'P-${1001 + i}'),
          i.isEven
              ? const PicPosPillCell('نشط', Color(0xFF22C55E))
              : const PicPosPillCell('تحت الحد', Color(0xFFF59E0B)),
          const PicPosTextCell('128'),
          const PicPosTextCell('9.250'),
        ],
      ),
  ],
  totals: const ['المجموع', '', '3,072', '222.000'],
);

const _figures = [
  PicPosFigure(label: 'سعر البيع', value: '9.250', unit: 'JOD'),
  PicPosFigure(label: 'التكلفة', value: '5.550', unit: 'JOD'),
  PicPosFigure(label: 'الرصيد', value: '128'),
  PicPosFigure(label: 'تحت الحد', value: '3', tone: PicPosTone.warn),
];

const _lines = [
  PicPosLedgerLine('الباركود', '6250010010'),
  PicPosLedgerLine('التصنيف', 'مواد غذائية'),
  PicPosLedgerLine('المستودع', 'المستودع الرئيسي — صالة العرض'),
  PicPosLedgerLine('الفرق', '−35.000', tone: PicPosTone.bad),
];

Widget _panel() => PicPosDetailPanel(
  title: 'أرز بسمتي طويل الحبة 5 كغم',
  subtitle: 'P-1008',
  tags: const [
    PicPosPill('نشط', tone: PicPosTone.ok),
    PicPosPill('تحت الحد', tone: PicPosTone.warn),
  ],
  note: 'لا يُحذف صنفٌ له حركة.',
  actions: [
    PicPosWideAction(
      FilledButton(onPressed: () {}, child: const Text('تعديل')),
    ),
    OutlinedButton(onPressed: () {}, child: const Text('بطاقة الصنف')),
    OutlinedButton(onPressed: () {}, child: const Text('طباعة ملصق')),
    PicPosWideAction(
      Builder(
        builder: (context) => OutlinedButton(
          onPressed: () {},
          style: PicPosButtonStyles.dangerOutlined(context),
          child: const Text('حذف'),
        ),
      ),
    ),
  ],
  children: const [
    PicPosFigureGrid(figures: _figures),
    PicPosPanelSection('البيانات'),
    PicPosLedgerLines(lines: _lines),
    PicPosPanelSection('الأسعار'),
    PicPosLedgerLines(lines: [..._lines, ..._lines, ..._lines]),
  ],
);

Widget _search() => const SizedBox(
  width: 220,
  child: TextField(decoration: InputDecoration(hintText: 'بحث')),
);

Widget _split() => PicPosSplitLayout(
  list: PicPosListBox(
    toolbar: [
      _search(),
      OutlinedButton(onPressed: () {}, child: const Text('كل التصنيفات')),
    ],
    summary: '128 صنفاً',
    footer: const [Text('المحدّد 3'), Text('القيمة 1,204.500')],
    child: ListView(
      children: [
        for (var i = 0; i < 20; i++) ListTile(title: Text('صنف ${i + 1}')),
      ],
    ),
  ),
  panel: _panel(),
);

Widget _fullTable() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const PicPosKpiLine(figures: _figures),
    const SizedBox(height: 8),
    PicPosFilterRow(
      end: TextButton(onPressed: () {}, child: const Text('مسح الفلاتر')),
      children: [
        _search(),
        for (final t in ['الكل', 'عملاء', 'موردون', 'متأخّرون', 'موقوفون'])
          ChoiceChip(label: Text(t), selected: t == 'الكل', onSelected: (_) {}),
      ],
    ),
    const SizedBox(height: 8),
    Expanded(child: demoTable()),
  ],
);

PicPosFilterSidebar _sidebar() => PicPosFilterSidebar(
  totals: const [
    PicPosLedgerLine('الأصناف', '128'),
    PicPosLedgerLine('القيمة', '1,204.500'),
  ],
  children: [
    _search(),
    const PicPosPanelSection('المستودع'),
    PicPosOptionList<int>(
      selected: 1,
      onSelect: (_) {},
      options: const [
        PicPosListOption(0, 'كل المستودعات', count: '128'),
        PicPosListOption(1, 'المستودع الرئيسي', count: '96'),
        PicPosListOption(2, 'صالة العرض', count: '32'),
      ],
    ),
    const PicPosPanelSection('التصنيف'),
    PicPosOptionList<int>(
      selected: 0,
      onSelect: (_) {},
      options: [
        for (var i = 0; i < 7; i++) PicPosListOption(i, 'تصنيف ${i + 1}'),
      ],
    ),
  ],
);

Widget _filters() =>
    PicPosSidebarLayout.filters(sidebar: _sidebar(), child: demoTable());

Widget _groups() =>
    PicPosSidebarLayout.groups(sidebar: _sidebar(), child: demoTable());

Widget _report() =>
    PicPosSidebarLayout.report(sidebar: _sidebar(), child: demoTable());

Widget _document() => PicPosDocumentLayout(
  side: const PicPosBox(
    padding: EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(decoration: InputDecoration(labelText: 'العميل')),
        SizedBox(height: 8),
        TextField(decoration: InputDecoration(labelText: 'المستودع')),
        PicPosPanelSection('بيانات المستند'),
        PicPosLedgerLines(lines: _lines),
        PicPosPanelSection('الائتمان'),
        PicPosLedgerLines(lines: [..._lines, ..._lines]),
      ],
    ),
  ),
  lines: demoTable(),
  bar: PicPosDocumentBar(
    flex: const [3, 2, 2, 3],
    zones: [
      const PicPosLedgerLines(
        lines: [
          PicPosLedgerLine('المجموع الفرعي', '222.000'),
          PicPosLedgerLine('الضريبة 16%', '35.520'),
        ],
      ),
      const PicPosFigureView(PicPosFigure(label: 'الخصم', value: '5.000')),
      const PicPosDocumentTotal(
        label: 'الصافي',
        value: '252.520',
        currency: 'JOD',
      ),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: () {},
          child: const Text('مراجعة واعتماد'),
        ),
      ),
    ],
  ),
);

Widget _form() => PicPosFormLayout(
  form: Column(
    children: [
      for (final f in ['العميل', 'المبلغ', 'الصندوق', 'التاريخ', 'البيان'])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(decoration: InputDecoration(labelText: f)),
        ),
    ],
  ),
  live: demoTable(),
  saveBar: PicPosSaveBar(
    reason: 'أدخل مبلغاً أكبر من صفر.',
    blocked: true,
    secondary: [
      OutlinedButton(onPressed: () {}, child: const Text('طباعة A4')),
    ],
    primary: const FilledButton(onPressed: null, child: Text('حفظ السند')),
  ),
);

Widget _settings() => ListView(
  children: [
    for (var i = 0; i < 6; i++)
      PicPosSettingsBlock(
        title: 'الضريبة',
        effect: 'تُطبَّق على كل فاتورة جديدة، ولا تغيّر الفواتير السابقة.',
        child: SwitchListTile(
          value: i.isEven,
          onChanged: (_) {},
          title: const Text('تفعيل ضريبة المبيعات'),
        ),
      ),
  ],
);

Widget _master() => PicPosSplitLayout.masterData(
  list: PicPosListBox(
    toolbar: [_search()],
    child: ListView(
      children: [
        for (var i = 0; i < 12; i++) ListTile(title: Text('وحدة ${i + 1}')),
      ],
    ),
  ),
  form: const PicPosDetailPanel(
    title: 'وحدة جديدة',
    actions: [FilledButton(onPressed: null, child: Text('حفظ'))],
    children: [
      SizedBox(height: 8),
      TextField(decoration: InputDecoration(labelText: 'اسم الوحدة')),
    ],
  ),
);

Widget _tree() => PicPosSplitLayout(
  list: PicPosListBox(
    child: ListView(
      children: [
        for (var i = 0; i < 24; i++)
          PicPosTreeRow(
            label: 'تصنيفٌ باسمٍ طويلٍ يُختصر عند الضيق ${i + 1}',
            depth: i % 4,
            expanded: i % 4 == 3 ? null : i.isEven,
            onToggle: () {},
            selected: i == 2,
            onTap: () {},
            trailing: const PicPosPill('12'),
          ),
      ],
    ),
  ),
  panel: _panel(),
);

Widget _board() => PicPosBoard(
  columns: [
    for (final (i, t) in ['جديد', 'قيد التحضير', 'جاهز', 'مُسلَّم'].indexed)
      PicPosBoardColumn(
        title: t,
        itemCount: i == 3 ? 0 : 8,
        tone: PicPosTone.values[i],
        empty: const Center(child: Text('لا طلبات')),
        itemBuilder: (context, j) => Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.picposHairline),
          ),
          child: Text('طلب ${j + 1}'),
        ),
      ),
  ],
);

Widget _editor() => PicPosEditorLayout(
  toolStrip: [
    for (final i in [PhosphorIconsBold.arrowUUpLeft, PhosphorIconsBold.trash])
      PicPosIconButton(
        icon: i,
        tooltip: 'أداة',
        dense: true,
        onPressed: () {},
      ),
  ],
  tools: ListView(
    children: [
      for (var i = 0; i < 12; i++) ListTile(title: Text('عنصر ${i + 1}')),
    ],
  ),
  canvas: const Center(child: Text('القماش')),
  properties: ListView(
    padding: const EdgeInsets.all(12),
    children: const [
      PicPosPanelSection('الخصائص'),
      PicPosLedgerLines(lines: _lines),
    ],
  ),
);

Widget _blocking() => PicPosBlockingPage(
  icon: PhosphorIconsBold.lockKey,
  title: 'تسجيل الدخول',
  message: 'أدخل اسم المستخدم وكلمة المرور.',
  children: [
    const TextField(decoration: InputDecoration(labelText: 'اسم المستخدم')),
    const SizedBox(height: 12),
    FilledButton(onPressed: () {}, child: const Text('دخول')),
  ],
);