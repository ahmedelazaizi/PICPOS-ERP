// طباعةُ تذكرةِ مطبخٍ على طابعة الرئيسي بلا أيِّ حوار: الطالبُ جهازٌ آخر، ولا
// أحدَ أمام شاشة الرئيسي ليجيب.
import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/repositories/printers_repository_impl.dart';
import '../invoice_generator.dart';
import '../printer_resolver.dart';
import '../templated_invoice_service.dart' show TemplatePrintException;
import 'table_wire.dart';

/// طابعةُ التصنيف [categoryPrinterId] إن كانت فعّالة، وإلّا طابعةُ «المطبخ».
/// يرمي [TemplatePrintException] برسالةٍ تُعرَض متى لم تخرج التذكرة.
Future<void> printKitchenTicket(
  AppDatabase db,
  KitchenTicketPrintJob job, {
  int? categoryPrinterId,
}) async {
  final assigned = await db.getPrinterById(categoryPrinterId);
  final profile = assigned != null && assigned.isActive
      ? assigned
      : await db.getActivePrinterByPurpose('kitchen');
  if (profile == null) {
    throw TemplatePrintException(
        tr('لا توجد طابعة مطبخ مضبوطة على الجهاز الرئيسي.'));
  }
  final system = await PrinterResolver.resolveByPrinter(profile);
  if (system == null) {
    throw TemplatePrintException(tr(
        'تعذّر الوصول إلى الطابعة «{p0}» من الجهاز الرئيسي. تأكد أنها موصولة ومشغّلة.',
        {'p0': profile.name}));
  }
  final printed = await InvoiceGenerator.printWorkOrderReceipt(
    orderNumber: job.ticket.orderNumber,
    date: DateTime.now(),
    categoryName: job.categoryName ?? '',
    items: [
      for (final l in job.lines)
        InvoiceItem(
            name: l.name, quantity: l.quantity, price: 0, total: 0, note: l.note),
    ],
    orderType: job.orderType,
    orderNotes: job.orderNote,
    customerName: job.tableName,
    printerId: profile.id,
    printersRepo: _OnePrinter(db, profile.copyWith(name: system.name)),
    db: db,
  );
  if (!printed) {
    throw TemplatePrintException(
        tr('لم تخرج التذكرة من الطابعة «{p0}».', {'p0': profile.name}));
  }
}

/// المولّدُ الاحتياطيُّ (بلا قالب مطبخ) يختار طابعتَه بالغرض وحدَه، ويفتح
/// حوارَ الطباعة إن لم يجدها؛ فيُعطى الطابعةَ المحسومةَ هنا.
class _OnePrinter extends PrintersRepositoryImpl {
  _OnePrinter(super.db, this._printer);
  final Printer _printer;

  @override
  Future<Printer?> getActivePrinterByPurpose(String purpose) async => _printer;
}
