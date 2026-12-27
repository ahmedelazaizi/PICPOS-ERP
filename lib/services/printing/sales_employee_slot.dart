// SELL-1 — «موظف البيع» على ورقة فاتورة المبيعات (A4/A5) بأيّ قالب.
//
// القوالبُ تعيش في قاعدة كلّ عميلٍ ومنها ما صمّمه بنفسه، فعنصرٌ جديدٌ في ملفّات
// الأصول لا يصل قالباً قائماً. وكلُّ قوالب البيع المشحونة فيها خانةُ
// `cashier_name`، فتأخذ الخانةُ «موظف البيع» وتسميتَه حين يُختار للفاتورة موظف.
// وقالبٌ بلا هذه الخانة يحمل الاسمَ في أوّل الملاحظات فلا يضيع.
//
// بلا موظفٍ، أو على ورقٍ حراريّ: لا يتغيّر شيء.
import 'package:drift/drift.dart' show Value;

import '../../data/database/database.dart' show InvoiceTemplateElement;

const kSalesEmployeeLabelAr = 'موظف البيع';
const kSalesEmployeeLabelEn = 'Salesperson';

/// أضيقُ ورقةٍ تُعامَل «فاتورة» لا إيصالاً (A5 = ١٤٨مم).
const _kMinSheetWidthMm = 140.0;

typedef SalesEmployeeSlot = ({
  List<InvoiceTemplateElement> elements,
  String? cashierName,
  String? notes,
});

SalesEmployeeSlot placeSalesEmployee(
  List<InvoiceTemplateElement> elements, {
  required String? salesEmployee,
  required double paperWidthMm,
  required String locale,
  String? cashierName,
  String? notes,
}) {
  final name = salesEmployee?.trim() ?? '';
  if (name.isEmpty || paperWidthMm < _kMinSheetWidthMm) {
    return (elements: elements, cashierName: cashierName, notes: notes);
  }
  final label = locale == 'en' ? kSalesEmployeeLabelEn : kSalesEmployeeLabelAr;
  if (!elements.any(_isCashierValue)) {
    final rest = notes?.trim() ?? '';
    return (
      elements: elements,
      cashierName: cashierName,
      notes: rest.isEmpty ? '$label: $name' : '$label: $name | $rest',
    );
  }
  return (
    elements: [
      for (final e in elements)
        if (_isCashierValue(e))
          e.copyWith(
            labelAr: _relabel(e.labelAr, kSalesEmployeeLabelAr),
            labelEn: _relabel(e.labelEn, kSalesEmployeeLabelEn),
          )
        else if (_isCashierLabel(e))
          e.copyWith(content: Value(label))
        else
          e,
    ],
    cashierName: name,
    notes: notes,
  );
}

bool _isCashierValue(InvoiceTemplateElement e) =>
    e.isVisible &&
    (e.elementType == 'cashier_name' ||
        (e.elementType == 'variable' && e.content == 'cashier_name'));

/// تسميةٌ في عنصرٍ مستقلٍّ مربوطةٌ بالخانة بشرطها (`cashier_name != 0`).
bool _isCashierLabel(InvoiceTemplateElement e) =>
    e.elementType == 'text' && (e.condition ?? '').contains('cashier_name');

/// تسميةٌ فارغةٌ تبقى فارغة: تسميتُها في عنصرٍ آخر.
Value<String?> _relabel(String? current, String label) =>
    (current ?? '').trim().isEmpty ? const Value.absent() : Value(label);
