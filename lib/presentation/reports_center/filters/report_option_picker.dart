import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'report_filter_options.dart';

/// يختار قيمة أو أكثر من خيارات تُحمَّل عند الفتح. `null` = إلغاء، والقائمة
/// الفارغة = الكل.
Future<List<Object>?> showReportOptionPicker(
  BuildContext context, {
  required String title,
  required List<Object> selected,
  required Future<List<ReportFilterOption>> Function() load,
}) =>
    showDialog<List<Object>>(
      context: context,
      builder: (_) =>
          _ReportOptionPicker(title: title, selected: selected, load: load),
    );

class _ReportOptionPicker extends StatefulWidget {
  const _ReportOptionPicker({
    required this.title,
    required this.selected,
    required this.load,
  });

  final String title;
  final List<Object> selected;
  final Future<List<ReportFilterOption>> Function() load;

  @override
  State<_ReportOptionPicker> createState() => _ReportOptionPickerState();
}

class _ReportOptionPickerState extends State<_ReportOptionPicker> {
  late final Set<Object> _selected = {...widget.selected};
  late Future<List<ReportFilterOption>> _options = widget.load();
  String _search = '';

  void _toggle(Object value) => setState(() {
        if (!_selected.remove(value)) _selected.add(value);
      });

  void _retry() => setState(() => _options = widget.load());

  bool _matches(ReportFilterOption option) {
    final wanted = _search.trim().toLowerCase();
    return wanted.isEmpty ||
        option.label.toLowerCase().contains(wanted) ||
        (option.detail?.toLowerCase().contains(wanted) ?? false);
  }

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.funnel,
        title: widget.title,
        width: 420,
        scrollable: false,
        onCancel: () => Navigator.pop(context),
        primaryAction: PicPosDialogAction(
          label: tr('تم'),
          icon: PhosphorIconsBold.check,
          onPressed: () => Navigator.pop(context, [..._selected]),
        ),
        secondaryActions: [
          PicPosDialogAction(
            label: tr('الكل'),
            onPressed: _selected.isEmpty ? null : () => setState(_selected.clear),
          ),
        ],
        body: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: tr('بحث'),
              prefixIcon: const Icon(Icons.search, size: IconScale.action),
            ),
            onChanged: (text) => setState(() => _search = text),
          ),
          SizedBox(
            height: 300,
            child: FutureBuilder(
              future: _options,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const PicPosSkeleton(rowHeight: 32);
                }
                if (snapshot.hasError) {
                  return PicPosEmptyState(
                    icon: PhosphorIconsBold.warningCircle,
                    title: tr('تعذر تحميل الخيارات'),
                    action: OutlinedButton(
                      onPressed: _retry,
                      child: Text(tr('إعادة المحاولة')),
                    ),
                  );
                }
                return _list(context, snapshot.requireData);
              },
            ),
          ),
        ],
      );

  Widget _list(BuildContext context, List<ReportFilterOption> options) {
    final shown = options.where(_matches).toList();
    if (shown.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.magnifyingGlass,
        title: options.isEmpty ? tr('لا توجد خيارات') : tr('لا توجد نتائج'),
      );
    }
    return ListView.builder(
      itemExtent: 38,
      itemCount: shown.length,
      itemBuilder: (context, i) {
        final option = shown[i];
        final on = _selected.contains(option.value);
        return Material(
          color: on ? context.picposSel : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _toggle(option.value),
            child: Row(
              children: [
                ExcludeFocus(
                  child: Checkbox(
                    value: on,
                    onChanged: (_) => _toggle(option.value),
                  ),
                ),
                Expanded(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      color: context.picposText,
                    ),
                  ),
                ),
                if (option.detail != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: Text(
                      option.detail!,
                      style: TextStyle(
                        fontSize: FontScale.micro,
                        color: context.picposMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}