import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/models/nav_search.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'reports_center_controller.dart';
import 'reports_center_slots.dart';

/// قائمة تقارير القسم المختار، والأقسام الأخرى في محدد القسم أعلاها. والبحث
/// يجد في الأقسام كلها، ويفتح مستنداً برقمه.
class ReportListPanel extends StatefulWidget {
  const ReportListPanel({
    super.key,
    required this.controller,
    required this.onCollapse,
    this.favorites,
    this.onOpened,
    this.onFindDocument,
  });

  final ReportsCenterController controller;
  final VoidCallback onCollapse;
  final ReportFavorites? favorites;

  /// بعد فتح تقرير: اللوحة المنبثقة تُغلق نفسها.
  final VoidCallback? onOpened;
  final ValueChanged<String>? onFindDocument;

  @override
  State<ReportListPanel> createState() => _ReportListPanelState();
}

class _ReportListPanelState extends State<ReportListPanel> {
  static final _digit = RegExp('[0-9\u0660-\u0669\u06F0-\u06F9]');

  final TextEditingController _text = TextEditingController();

  ReportsCenterController get _controller => widget.controller;
  String get _query => _text.text.trim();

  /// ما كُتب قد يكون رقم مستند: فيه رقم.
  bool get _mayBeDocument =>
      widget.onFindDocument != null && _query.contains(_digit);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// كل كلمة مكتوبة موجودة في اسم التقرير أو وصفه، والمطابق بالاسم أولاً.
  List<ReportDefinition> _found() {
    final words = normalizeArabicForSearch(_query).split(' ');
    bool has(String text) {
      final normal = normalizeArabicForSearch(text);
      return words.every(normal.contains);
    }

    final byTitle = [
      for (final r in _controller.reports)
        if (has(r.title())) r,
    ];
    return [
      ...byTitle,
      for (final r in _controller.reports)
        if (!byTitle.contains(r) && has('${r.title()} ${r.subtitle()}')) r,
    ];
  }

  void _open(ReportDefinition report) {
    _controller.open(report.id);
    if (_query.isNotEmpty) setState(_text.clear);
    widget.onOpened?.call();
  }

  void _submit() {
    if (_query.isEmpty) return;
    if (_mayBeDocument) return widget.onFindDocument!(_query);
    final first = _found().firstOrNull;
    if (first != null) _open(first);
  }

  @override
  Widget build(BuildContext context) {
    final section = _controller.section;
    final searching = _query.isNotEmpty;
    final reports = searching
        ? _found()
        : section == null
            ? const <ReportDefinition>[]
            : _controller.reportsIn(section);
    final openId = _controller.current?.definition.id;
    return PicPosBox(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('أقسام التقارير'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.title,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
              ),
              PicPosIconButton(
                key: const Key('report_list_collapse'),
                icon: PhosphorIconsBold.sidebarSimple,
                tooltip: tr('إخفاء القائمة'),
                dense: true,
                onPressed: widget.onCollapse,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _searchField(),
          const SizedBox(height: 8),
          if (_mayBeDocument)
            _DocumentTile(
              number: _query,
              onTap: () => widget.onFindDocument!(_query),
            )
          else if (!searching && section != null)
            _SectionPicker(_controller, section),
          const SizedBox(height: 8),
          Expanded(
            child: searching && reports.isEmpty && !_mayBeDocument
                ? Text(
                    tr('لا تقرير بهذا الاسم'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w600,
                      color: context.picposMuted,
                    ),
                  )
                : ListView.separated(
                    // مكان شريط التمرير، فلا يغطي النجوم.
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    itemCount: reports.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (context, i) => _ReportTile(
                      report: reports[i],
                      selected: reports[i].id == openId,
                      showsSection: searching,
                      favorites: widget.favorites,
                      onTap: () => _open(reports[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() => SizedBox(
        height: 36,
        child: TextField(
          key: const Key('report_list_search'),
          controller: _text,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
          style: const TextStyle(fontSize: FontScale.bodySmall),
          decoration: InputDecoration(
            hintText: widget.onFindDocument == null
                ? tr('بحث')
                : tr('اسم تقرير أو رقم مستند'),
            prefixIcon: const Icon(Icons.search, size: IconScale.small),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('مسح'),
                    iconSize: IconScale.small,
                    onPressed: () => setState(_text.clear),
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
      );
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({required this.number, required this.onTap});

  final String number;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.picposSel2,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: const Key('report_find_document'),
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Icon(PhosphorIconsBold.fileText,
                  size: IconScale.small, color: context.picposBrandInk),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('فتح المستند رقم {number}',
                      {'number': '\u2066$number\u2069'}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w800,
                    color: context.picposBrandInk,
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

class _SectionPicker extends StatelessWidget {
  const _SectionPicker(this.controller, this.section);

  final ReportsCenterController controller;
  final ReportSection section;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => MenuAnchor(
          menuChildren: [
            for (final s in controller.sections)
              MenuItemButton(
                key: ValueKey('report_section_${s.name}'),
                style: MenuItemButton.styleFrom(
                  minimumSize: Size(constraints.maxWidth, 38),
                ),
                trailingIcon: Text('${controller.reportsIn(s).length}'),
                onPressed: () => controller.selectSection(s),
                child: Text(s.label),
              ),
          ],
          builder: (context, menu, _) => Semantics(
            button: true,
            label: tr('القسم'),
            child: Material(
              color: context.picposField,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: context.picposHairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('report_section_picker'),
                onTap: () => menu.isOpen ? menu.close() : menu.open(),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          section.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: FontScale.body,
                            fontWeight: FontWeight.w800,
                            color: context.picposText,
                          ),
                        ),
                      ),
                      Icon(Icons.expand_more,
                          size: IconScale.action, color: context.picposMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({
    required this.report,
    required this.selected,
    required this.showsSection,
    required this.favorites,
    required this.onTap,
  });

  final ReportDefinition report;
  final bool selected;

  /// اسم القسم تحت التقرير، حين تجمع القائمة أقساماً.
  final bool showsSection;
  final ReportFavorites? favorites;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final favorite = favorites?.ids.contains(report.id) ?? false;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? context.picposSel2 : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: ValueKey('report_tile_${report.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 38),
            padding: const EdgeInsetsDirectional.only(start: 10),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: report.subtitle(),
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text.rich(
                      TextSpan(
                        text: report.title(),
                        children: [
                          if (showsSection)
                            TextSpan(
                              text: '\n${report.section.label}',
                              style: TextStyle(
                                fontSize: FontScale.micro,
                                fontWeight: FontWeight.w600,
                                color: context.picposMuted,
                              ),
                            ),
                        ],
                      ),
                      maxLines: showsSection ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        height: 1.35,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected
                            ? context.picposBrandInk
                            : context.picposText,
                      ),
                    ),
                  ),
                ),
                if (favorites != null)
                  IconButton(
                    key: ValueKey('report_favorite_${report.id}'),
                    onPressed: () => favorites!.onToggle(report.id),
                    tooltip: favorite
                        ? tr('إزالة من المفضلة')
                        : tr('إضافة إلى المفضلة'),
                    iconSize: IconScale.small,
                    color:
                        favorite ? context.picposBrandInk : context.picposMuted,
                    icon: Icon(favorite
                        ? PhosphorIconsFill.star
                        : PhosphorIconsRegular.star),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
