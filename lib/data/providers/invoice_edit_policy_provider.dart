import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/invoice_edit_policy.dart';
import 'providers.dart';

/// هل الفواتيرُ الصادرةُ مقفلةٌ بسياسة الشركة (invoice_edit_policy، و-2)؟
/// واجهاتُ التعديل والحذف تُخفى/تُعطَّل حين 	rue. أثناء التحميل: 	rue
/// (الاتجاهُ الآمن). المنعُ الفعليُّ على المضيف والـDAO لا هنا.
final invoiceEditLockedProvider = FutureProvider.autoDispose<bool>((ref) {
  final db = ref.watch(databaseProvider);
  return InvoiceEditPolicy.isLocked(db.getSettingValue);
});

/// تلميحُ الزرّ المخفيّ/المعطَّل.
const kInvoiceLockedHint =
    'الفاتورة الصادرة لا تُعدَّل ولا تُلغى: صحّح بمردود مرتبط بالفاتورة';
