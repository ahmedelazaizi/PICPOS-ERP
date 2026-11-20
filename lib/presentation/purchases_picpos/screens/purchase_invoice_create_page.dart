// S4.1 — مدخل «فاتورة مشتريات» (إنشاء) في قائمة المشتريات، بنمط المبيعات.
//
// صفحةٌ رقيقةٌ تفتح **النموذجَ القائم** (`openPicPosInvoiceForm` →
// `PicPosInvoiceForm` بنمط المشتريات) مباشرةً بعد أوّل إطار، بلا لمسِ ملفّات
// النموذج. وبعد الحفظ أو الإلغاء يبقى المستخدمُ على قائمة الفواتير نفسِها.
//
// ⚠️ الصلاحيةُ على المدخل والنطاق `purchases_create`، ودالّةُ الفتح تفحصها
// أيضاً (`ensurePermission`).
import 'package:flutter/widgets.dart';

import 'purchases_picpos_screen.dart';

/// صفحةُ إنشاء فاتورة مشتريات (PicPos وحدَها).
class PurchaseInvoiceCreatePage extends StatelessWidget {
  const PurchaseInvoiceCreatePage({super.key});

  @override
  Widget build(BuildContext context) =>
      const PurchasesPicposScreen(openCreateOnStart: true);
}
