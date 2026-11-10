// منتقي قالبٍ قابلٌ للبحث لحوار «ربط القالب بطابعة».
//
// ⚠️ **لماذا لا `DropdownButtonFormField`**: عناصرُه لا تُبحَث، وكان القالبُ
// الأعرضُ من الطابعة فيه `enabled: false` فيظهر ولا يُختار. عرضُ الورق هنا
// **تحذيرٌ لا مانع** — وتأكيدُ الحفظ في الحوار هو الحارس عند القصّ.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/nav_search.dart'
    show normalizeArabicForSearch;
import 'package:picpos_erp/services/printing/paper_compatibility.dart';

/// مدخلٌ في المنتقي — قالبٌ مع حكم توافقه على الطابعة المختارة.
class TemplatePickerEntry {
  const TemplatePickerEntry({
    required this.id,
    required this.name,
    required this.type,
    required this.category,
    required this.paperWidth,
    required this.fit,
  });

  final int id;
  final String name;
  final String type;
  final String category;
  final double paperWidth;
  final PaperFitVerdict fit;

  String get paperChip => paperChipFor(paperWidth);
}

/// شارةُ الورق: A4 / A5 للصفحات، وبالمليمتر للحراريّ (80mm / 58mm).
String paperChipFor(double widthMm) {
  if (widthMm >= 200) return 'A4';
  if (widthMm >= 140) return 'A5';
  final w = widthMm == widthMm.roundToDouble()
      ? widthMm.toStringAsFixed(0)
      : widthMm.toStringAsFixed(1);
  return '${w}mm';
}

const _categoryLabels = <String, String>{
  'invoice': 'فاتورة',
  'receipt': 'إيصال',
  'label': 'ملصق',
  'kitchen': 'مطبخ',
  'voucher': 'سند',
  'report': 'تقرير',
};

String _haystack(TemplatePickerEntry e) => normalizeArabicForSearch(
  [
    e.name,
    e.paperChip,
    '${e.paperWidth.round()} مم',
    e.category,
    _categoryLabels[e.category] ?? '',
  ].join(' '),
);

/// ترشيحٌ حيٌّ: كلُّ كلمةٍ في [query] يجب أن تُوجد (جزءَ نصٍّ) في الاسم أو
/// الورق أو الفئة، بعد تسوية التشكيل وأشكال الألف والياء/التاء المربوطة.
List<TemplatePickerEntry> filterTemplateEntries(
  List<TemplatePickerEntry> entries,
  String query,
) {
  final q = normalizeArabicForSearch(query);
  if (q.isEmpty) return entries;
  final tokens = q.split(' ');
  return [
    for (final e in entries)
      if (tokens.every(_haystack(e).contains)) e,
  ];
}

/// حقلٌ يفتح حوارَ البحث والاختيار.
class SearchableTemplatePicker extends StatelessWidget {
  const SearchableTemplatePicker({
    required this.entries,
    required this.selectedId,
    required this.onChanged,
    super.key,
  });

  final List<TemplatePickerEntry> entries;
  final int? selectedId;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    TemplatePickerEntry? selected;
    for (final e in entries) {
      if (e.id == selectedId) selected = e;
    }
    return InkWell(
      // المفتاحُ نفسُه الذي كان على القائمة المنسدلة القديمة.
      key: const ValueKey('binding-template-picker'),
      borderRadius: BorderRadius.circular(4),
      onTap: entries.isEmpty
          ? null
          : () async {
              final id = await showDialog<int>(
                context: context,
                builder: (_) => _TemplatePickerDialog(
                  entries: entries,
                  selectedId: selectedId,
                ),
              );
              if (id != null) onChanged(id);
            },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: tr('القالب'),
          suffixIcon: const Icon(Icons.search),
        ),
        child: Text(
          selected == null
              ? tr('اختر قالباً')
              : '${selected.name} · ${selected.paperChip}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _TemplatePickerDialog extends StatefulWidget {
  const _TemplatePickerDialog({
    required this.entries,
    required this.selectedId,
  });

  final List<TemplatePickerEntry> entries;
  final int? selectedId;

  @override
  State<_TemplatePickerDialog> createState() => _TemplatePickerDialogState();
}

class _TemplatePickerDialogState extends State<_TemplatePickerDialog> {
  final _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = filterTemplateEntries(widget.entries, _query);
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('اختيار القالب'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                        FocusScope.of(context).nextFocus(),
                  },
                  child: TextField(
                    key: const ValueKey('template-picker-search'),
                    controller: _ctrl,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('ابحث بالاسم أو الورق (A4 · 80mm) أو الفئة'),
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                    onSubmitted: (_) {
                      if (shown.isNotEmpty) {
                        Navigator.of(context).pop(shown.first.id);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: shown.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              tr('لا توجد قوالب مطابقة'),
                              key: const ValueKey('template-picker-empty'),
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final e = shown[i];
                            final warn = !e.fit.isOk;
                            return ListTile(
                              key: ValueKey('template-option-${e.id}'),
                              dense: true,
                              selected: e.id == widget.selectedId,
                              title: Text(
                                '${e.name} · ${e.paperChip}',
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: warn
                                  ? Text(
                                      e.fit.reason,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: e.fit.isRejected
                                            ? scheme.error
                                            : scheme.tertiary,
                                      ),
                                    )
                                  : null,
                              trailing: warn
                                  ? Icon(
                                      Icons.warning_amber_rounded,
                                      color: e.fit.isRejected
                                          ? scheme.error
                                          : scheme.tertiary,
                                    )
                                  : null,
                              onTap: () => Navigator.of(context).pop(e.id),
                            );
                          },
                        ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(tr('إلغاء')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
