// SELL-1 — خانةُ «موظف البيع» على قوالب A4 القائمة بلا تعديل القوالب نفسها.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/sales_employee_slot.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  SalesEmployeeSlot place(
    List<InvoiceTemplateElement> elements, {
    String? employee = 'سلمى',
    double width = 210,
    String? notes,
  }) =>
      placeSalesEmployee(
        elements,
        salesEmployee: employee,
        paperWidthMm: width,
        locale: 'ar',
        cashierName: 'أحمد',
        notes: notes,
      );

  /// عناصرُ قالب A4 المبذور الافتراضيّ كما هي في القاعدة.
  Future<List<InvoiceTemplateElement>> seeded() async {
    await db.seedDefaultTemplates();
    final r = await db.resolveTemplateFor(
      documentType: 'sales_invoice',
      category: 'invoice',
      paperType: 'a4',
    );
    return (await db.getTemplateWithData(r.templateId!))!.elements;
  }

  test('القالبُ المبذور بلا خانة كاشير: الاسمُ في سطر ملاحظاته الظاهر', () async {
    final before = await seeded();
    // عنصرُ الملاحظات موجودٌ في القالب، وإلا ضاع الاسمُ على الورق.
    expect(before.where((e) => e.isVisible && e.content == 'notes'), isNotEmpty);
    final slot = place(before);
    expect(slot.notes, 'موظف البيع: سلمى');
    expect(slot.cashierName, 'أحمد');
    expect(slot.elements.length, before.length);
  });

  test('قالبٌ فيه خانةُ كاشير: الخانةُ تصير «موظف البيع»', () async {
    final base = (await seeded()).firstWhere((e) => e.content == 'notes');
    final cashier = base.copyWith(
      content: const Value('cashier_name'),
      labelAr: const Value('الكاشير'),
    );
    final slot = place([cashier]);
    expect(slot.cashierName, 'سلمى');
    expect(slot.notes, isNull);
    expect(slot.elements.single.labelAr, kSalesEmployeeLabelAr);
  });

  test('قالبٌ بلا خانة: الاسمُ في أوّل الملاحظات، وما كتبه المستخدمُ يبقى', () {
    expect(place(const []).notes, 'موظف البيع: سلمى');
    expect(place(const [], notes: 'تسليم غداً').notes,
        'موظف البيع: سلمى | تسليم غداً');
    expect(place(const []).cashierName, 'أحمد');
  });

  test('بلا موظفٍ أو على ورقٍ حراريّ: لا يتغيّر شيء', () async {
    final elements = await seeded();
    for (final slot in [
      place(elements, employee: null, notes: 'ن'),
      place(elements, employee: '  ', notes: 'ن'),
      place(elements, width: 80, notes: 'ن'),
    ]) {
      expect(slot.elements, same(elements));
      expect((slot.cashierName, slot.notes), ('أحمد', 'ن'));
    }
  });
}
