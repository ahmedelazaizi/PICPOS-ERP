import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../../picpos_shell/picpos_page_header.dart';
import '../filters/report_filter_bar.dart';
import 'report_list_panel.dart';
import 'report_results.dart';
import 'reports_center_controller.dart';
import 'reports_center_slots.dart';

/// هيكل «مركز التقارير والتحليلات»: قائمة التقارير بجانب فلاتر التقرير
/// المفتوح ومؤشراته وجدوله.
///
/// القائمة تُطوى لتوسيع النتائج، وعلى العرض الضيق تصير لوحة تُفتح فوقها.
class ReportsCenterShell extends StatefulWidget {
  const ReportsCenterShell({
    super.key,
    required this.controller,
    this.slots = const ReportsCenterSlots(),
  });

  /// يملكه المستدعي ويتخلص منه، فتبقى الفلاتر عند العودة إلى المركز.
  final ReportsCenterController controller;
  final ReportsCenterSlots slots;

  @override
  State<ReportsCenterShell> createState() => _ReportsCenterShellState();
}

class _ReportsCenterShellState extends State<ReportsCenterShell> {
  /// دونه لا تتسع القائمة بجانب خمسة حقول فلاتر.
  static const double _wide = 940;

  bool _collapsed = false;
  bool _drawerOpen = false;
  bool _wantsExpanded = false;

  ReportsCenterController get _controller => widget.controller;

  /// للنتائج وحدها: فشل التنفيذ يعيد الفلاتر كي تُعدَّل.
  bool get _expanded =>
      _wantsExpanded && _controller.current?.result != null;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) =>
              _layout(context, wide: constraints.maxWidth >= _wide),
        ),
      );

  Widget _layout(BuildContext context, {required bool wide}) {
    final docked = wide && !_collapsed && !_expanded;
    final body = Padding(
      padding: const EdgeInsets.all(10),
      // الفرع نفسه في الحالتين يُبقي موضع التمرير وحقل البحث عند الطي.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (docked) ...[
            SizedBox(width: 232, child: _list()),
            const SizedBox(width: 10),
          ],
          Expanded(key: const ValueKey('report_work_area'), child: _work()),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_expanded)
          PicPosPageHeader(
            document: true,
            keepTitle: true,
            icon: PhosphorIconsBold.chartBar,
            title: tr('مركز التقارير والتحليلات'),
            actionsBar: [
              if (!docked)
                PicPosHeaderAction(
                  buttonKey: const Key('report_list_open'),
                  icon: PhosphorIconsBold.sidebarSimple,
                  label: tr('قائمة التقارير'),
                  priority: 1,
                  onPressed: () => setState(() {
                    if (wide) {
                      _collapsed = false;
                    } else {
                      _drawerOpen = true;
                    }
                  }),
                ),
              ...widget.slots.links,
            ],
          ),
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: body),
            if (_drawerOpen && !wide && !_expanded) ..._drawer(context),
          ]),
        ),
      ],
    );
  }

  Widget _list() => ReportListPanel(
        controller: _controller,
        favorites: widget.slots.favorites,
        onFindDocument: widget.slots.onFindDocument,
        onCollapse: () => setState(() {
          if (_drawerOpen) {
            _drawerOpen = false;
          } else {
            _collapsed = true;
          }
        }),
        onOpened: () {
          if (_drawerOpen) setState(() => _drawerOpen = false);
        },
      );

  List<Widget> _drawer(BuildContext context) => [
        Positioned.fill(
          child: ModalBarrier(
            color: Theme.of(context).dialogTheme.barrierColor ?? Colors.black54,
            onDismiss: () => setState(() => _drawerOpen = false),
          ),
        ),
        PositionedDirectional(
          start: 10,
          top: 10,
          bottom: 10,
          width: 264,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(() => _drawerOpen = false),
            },
            child: FocusScope(autofocus: true, child: _list()),
          ),
        ),
      ];

  Widget _work() {
    final session = _controller.current;
    if (session == null) {
      final blocked = _controller.blocked;
      return PicPosBox(
        radius: 17,
        child: PicPosEmptyState(
          icon: blocked == null
              ? PhosphorIconsBold.chartBar
              : PhosphorIconsBold.lockSimple,
          title: blocked?.message ??
              (_controller.reports.isEmpty
                  ? tr('لا توجد تقارير متاحة لك')
                  : tr('اختر تقريراً من القائمة')),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_expanded) ...[
          ReportFilterBar(controller: _controller, session: session),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: ReportResults(
            controller: _controller,
            session: session,
            slots: widget.slots,
            expanded: _expanded,
            onExpand: () => setState(() => _wantsExpanded = !_expanded),
          ),
        ),
      ],
    );
  }
}
