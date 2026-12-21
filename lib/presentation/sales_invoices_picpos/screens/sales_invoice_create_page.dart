// S4.1 — مدخل «فاتورة مبيعات» (إنشاء) في قائمة المبيعات (ص2 02 من طلبات الشركة).
//
// صفحةٌ رقيقةٌ تفتح **النموذجَ القائم** (`PicPosInvoiceForm` عبر `_createNewInvoice`)
// مباشرةً كصفحةٍ كاملة بعد أوّل إطار، بلا نسخ منطقٍ ولا لمسِ ملفّات النموذج.
// وبعد الحفظ أو الإلغاء يبقى المستخدمُ في هذه الفرعيّة، ومنها يعيده «رجوع» إلى الاستعلام.
//
// ⚠️ **الصلاحيةُ مُنفَّذةٌ مرّتين عن قصد**: مدخلُ القائمة والنطاقُ على
// `sales_create`، ودالّةُ الفتح نفسُها تفحص `ensurePermission(salesCreate)`.
import 'package:flutter/widgets.dart';

import 'sales_invoices_picpos_screen.dart';

/// صفحةُ إنشاء فاتورة مبيعات (PicPos وحدَها؛ نموذجُ الإنشاء المشترك).
class SalesInvoiceCreatePage extends StatelessWidget {
  const SalesInvoiceCreatePage({super.key});

  @override
  Widget build(BuildContext context) =>
      const SalesInvoicesPicposScreen(openCreateOnStart: true);
}
