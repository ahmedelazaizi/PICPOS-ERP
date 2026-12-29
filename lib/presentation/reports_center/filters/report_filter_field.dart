import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../shell/reports_center_controller.dart';
import 'report_field_box.dart';
import 'report_filter_draft.dart';
import 'report_option_picker.dart';

/// حقل فلتر واحد بحسب نوعه في المسجّل. يعدّل [draft] ولا يستعلم.
class ReportFilterField extends StatelessWidget {
  const ReportFilterField({
    super.key,
    required this.controller,
    required this.filter,
    required this.draft,
    required this.onChanged,
    this.required = false,
    this.invalid = false,
  });

  final ReportsCenterController controller;
  final ReportFilter filter;
  final ReportFilterDraft draft;
  final ValueChanged<ReportFilterDraft> onChanged;
  final bool required;
  final bool invalid;

  void _set(List<Object> values) =>
      onChanged(draft.withValues(filter.id, values, controller.registry));

  @override
  Widget build(BuildContext context) {
    final values = draft.valuesOf(filter.id);
    if (filter.kind == ReportFilterKind.number) {
      return _NumberField(
        label: filter.label(),
        required: required,
        value: values.firstOrNull as int?,
        onChanged: (n) => _set([?n]),
      );
    }
    return ReportFieldBox(
      label: filter.label(),
      value: _summary(values),
      icon: Icons.expand_more,
      isSet: values.isNotEmpty,
      required: required,
      invalid: invalid,
      onTap: () async {
        final picked = await showReportOptionPicker(
          context,
          title: filter.label(),
          selected: values,
          load: () => controller.loadOptions(filter, draft),
        );
        if (picked != null) _set(picked);
      },
    );
  }

  String _summary(List<Object> values) {
    if (values.isEmpty) return required ? tr('اختر') : tr('الكل');
    final only = values.length == 1
        ? controller.optionLabel(filter, values.single)
        : null;
    return only ?? tr('المحدد: {count}', {'count': values.length});
  }
}

/// حقل عدد صحيح (أيام). الفارغ = بلا فلتر.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.label,
    required this.required,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool required;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value?.toString() ?? '');

  @override
  void didUpdateWidget(_NumberField old) {
    super.didUpdateWidget(old);
    // «إعادة ضبط» تغيّر القيمة من خارج الحقل.
    if (widget.value != int.tryParse(_text.text)) {
      _text.text = widget.value?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ReportFieldLabel(widget.label, required: widget.required),
          const SizedBox(height: 2),
          SizedBox(
            height: 36,
            child: TextField(
              controller: _text,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              onChanged: (text) => widget.onChanged(int.tryParse(text)),
            ),
          ),
        ],
      );
}