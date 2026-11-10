// جزءٌ من editor_properties_panel.dart — خصائصُ الجدول وصفُّ العمود (نقلٌ حرفيّ بلا تغيير سلوك).
part of 'editor_properties_panel.dart';

// ═══════════════════════════════════════════════════════════════════════════

class _TableProperties extends StatelessWidget {
  const _TableProperties({
    required this.table,
    required this.onToggleColumn,
    required this.onMoveColumn,
    required this.onEditColumn,
    required this.onEditTable,
    this.onEditStyle,
  });

  final ValueChanged<TableSpec>? onEditStyle;
  final TableSpec table;
  final ValueChanged<String> onToggleColumn;
  final void Function(String, int) onMoveColumn;
  final void Function(
    String, {
    String? labelAr,
    String? labelEn,
    double? flex,
    int? decimals,
  })
  onEditColumn;
  final void Function({
    double? fontSize,
    double? headerFontSize,
    bool? bilingualHeaders,
    bool? repeatHeader,
    bool? keepRowTogether,
    bool? outerBorder,
    bool? horizontalLines,
    bool? verticalLines,
    double? rowHeightMm,
    double? lineWidth,
    String? lineColorHex,
    String? headerBackgroundHex,
    double? cellPaddingMm,
  })
  onEditTable;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PicPosSectionHeader(
          title: tr('جدول الأصناف'),
          subtitle: tr('{p0} من {p1} عمودٍ مُفعَّل', {
            'p0': table.visibleColumns.length,
            'p1': table.columns.length,
          }),
          icon: PhosphorIconsBold.table,
        ),
        if (onEditStyle != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: TableStyleControls(table: table, onChanged: onEditStyle!),
          ),
        _Section(
          title: tr('الخطوط والعناوين'),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _Stepper(
                      label: tr('خط البدن'),
                      value: table.fontSize,
                      step: 0.5,
                      decimals: 1,
                      onDelta: (d) => onEditTable(fontSize: table.fontSize + d),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Stepper(
                      label: tr('العناوين'),
                      value: table.headerFontSize,
                      step: 0.5,
                      decimals: 1,
                      onDelta: (d) =>
                          onEditTable(headerFontSize: table.headerFontSize + d),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _Stepper(
                      label: tr('ارتفاع الصف'),
                      value: table.rowHeightMm,
                      step: 0.5,
                      decimals: 1,
                      onDelta: (d) =>
                          onEditTable(rowHeightMm: table.rowHeightMm + d),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Stepper(
                      label: tr('حشو الخلية'),
                      value: table.cellPaddingMm,
                      step: 0.5,
                      decimals: 1,
                      onDelta: (d) =>
                          onEditTable(cellPaddingMm: table.cellPaddingMm + d),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: _Stepper(
                      label: tr('سُمك الخط'),
                      value: table.lineWidth,
                      step: 0.1,
                      decimals: 1,
                      onDelta: (d) =>
                          onEditTable(lineWidth: table.lineWidth + d),
                    ),
                  ),
                ],
              ),
              _OptionRow(
                icon: PhosphorIconsBold.square,
                title: tr('إطار خارجي'),
                sub: tr('إظهار حدّ حول الجدول'),
                on: table.outerBorder,
                onTap: () => onEditTable(outerBorder: !table.outerBorder),
              ),
              _OptionRow(
                icon: PhosphorIconsBold.lineSegment,
                title: tr('خطوط أفقية'),
                sub: tr('إظهار فواصل الصفوف'),
                on: table.horizontalLines,
                onTap: () =>
                    onEditTable(horizontalLines: !table.horizontalLines),
              ),
              _OptionRow(
                icon: PhosphorIconsBold.lineSegment,
                title: tr('خطوط عمودية'),
                sub: tr('إظهار فواصل الأعمدة'),
                on: table.verticalLines,
                onTap: () => onEditTable(verticalLines: !table.verticalLines),
              ),
              Text(
                tr('لون الخطوط'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final color in const [
                    '#222222',
                    '#4A80E8',
                    '#16A34A',
                    '#DC2626',
                  ])
                    ChoiceChip(
                      label: Text(color),
                      selected: table.lineColorHex == color,
                      onSelected: (_) => onEditTable(lineColorHex: color),
                    ),
                ],
              ),
              Text(
                tr('خلفية الرأس'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final color in const [
                    '#FFFFFF',
                    '#F1F5F9',
                    '#DBEAFE',
                    '#DCFCE7',
                  ])
                    ChoiceChip(
                      label: Text(color),
                      selected: table.headerBackgroundHex == color,
                      onSelected: (_) =>
                          onEditTable(headerBackgroundHex: color),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _OptionRow(
                icon: PhosphorIconsBold.translate,
                title: tr('عناوين ثنائية'),
                sub: tr(
                  'سطرٌ إنجليزيٌّ تحت العربي — يُطفأ تلقائياً على الحراري',
                ),
                on: table.bilingualHeaders,
                onTap: () =>
                    onEditTable(bilingualHeaders: !table.bilingualHeaders),
              ),
              _OptionRow(
                icon: PhosphorIconsBold.repeat,
                title: tr('تكرار رأس الجدول'),
                sub: tr('رؤوسُ الأعمدة تُعاد على كل صفحة'),
                on: table.repeatHeader,
                onTap: () => onEditTable(repeatHeader: !table.repeatHeader),
              ),
              _OptionRow(
                icon: PhosphorIconsBold.scissors,
                title: tr('منع قطع الصف'),
                sub: tr('الصفُّ لا ينقسم بين صفحتين'),
                on: table.keepRowTogether,
                onTap: () =>
                    onEditTable(keepRowTogether: !table.keepRowTogether),
              ),
            ],
          ),
        ),
        for (var i = 0; i < table.columns.length; i++)
          _ColumnRow(
            column: table.columns[i],
            first: i == 0,
            last: i == table.columns.length - 1,
            onToggle: () => onToggleColumn(table.columns[i].key),
            onUp: () => onMoveColumn(table.columns[i].key, -1),
            onDown: () => onMoveColumn(table.columns[i].key, 1),
            onEdit:
                ({
                  String? labelAr,
                  String? labelEn,
                  double? flex,
                  int? decimals,
                }) => onEditColumn(
                  table.columns[i].key,
                  labelAr: labelAr,
                  labelEn: labelEn,
                  flex: flex,
                  decimals: decimals,
                ),
          ),
        if (onEditStyle != null)
          TableRowLayoutControls(table: table, onChanged: onEditStyle!),
      ],
    );
  }
}

class _ColumnRow extends StatefulWidget {
  const _ColumnRow({
    required this.column,
    required this.first,
    required this.last,
    required this.onToggle,
    required this.onUp,
    required this.onDown,
    required this.onEdit,
  });

  final TableColumn column;
  final bool first;
  final bool last;
  final VoidCallback onToggle;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final void Function({
    String? labelAr,
    String? labelEn,
    double? flex,
    int? decimals,
  })
  onEdit;

  @override
  State<_ColumnRow> createState() => _ColumnRowState();
}

class _ColumnRowState extends State<_ColumnRow> {
  late final TextEditingController _ar;
  late final TextEditingController _en;

  @override
  void initState() {
    super.initState();
    _ar = TextEditingController(text: widget.column.labelAr);
    _en = TextEditingController(text: widget.column.labelEn);
  }

  @override
  void didUpdateWidget(_ColumnRow old) {
    super.didUpdateWidget(old);
    // العمودُ يتبدّل بالترتيب لا بالمعرِّف — فالمقارنةُ على المفتاح.
    if (old.column.key == widget.column.key) return;
    _ar.text = widget.column.labelAr;
    _en.text = widget.column.labelEn;
  }

  @override
  void dispose() {
    _ar.dispose();
    _en.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.column;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.visible ? null : context.picposField,
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniButton(
                    icon: PhosphorIconsBold.caretUp,
                    onTap: widget.first ? null : widget.onUp,
                  ),
                  _MiniButton(
                    icon: PhosphorIconsBold.caretDown,
                    onTap: widget.last ? null : widget.onDown,
                  ),
                ],
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: widget.onToggle,
                child: Icon(
                  c.visible
                      ? PhosphorIconsBold.checkCircle
                      : PhosphorIconsBold.circle,
                  size: 17,
                  color: c.visible ? AppColors.success : context.picposMuted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Field(
                  label: tr('عربي'),
                  controller: _ar,
                  dense: true,
                  onChanged: (v) => widget.onEdit(labelAr: v),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _Field(
                  label: 'English',
                  controller: _en,
                  ltr: true,
                  dense: true,
                  onChanged: (v) => widget.onEdit(labelEn: v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: _Stepper(
                  label: tr('عرض'),
                  value: c.flex,
                  step: 0.2,
                  decimals: 1,
                  onDelta: (d) => widget.onEdit(flex: c.flex + d),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stepper(
                  label: tr('خانات'),
                  value: c.decimals.toDouble(),
                  step: 1,
                  decimals: 0,
                  onDelta: (d) =>
                      widget.onEdit(decimals: c.decimals + d.round()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
