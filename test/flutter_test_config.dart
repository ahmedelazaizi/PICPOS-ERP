// تهيئةٌ عامّة لكلّ اختبارات هذا المجلد وما تحته.
//
// قرار المحاسب ح-7 (P-1): القيمةُ `open` للمفتاح `invoice_edit_policy` أُسقطت في
// الإنتاج (كلُّ قيمةٍ = `locked`). عشراتُ الاختبارات القديمة تضبط `open` لتمارس
// منطقَ الـDAO نفسَه (الإلغاء/التعديل) لا سياسةَ القفل؛ فتُبقيها هذه التهيئةُ
// فعّالةً للاختبارات وحدَها. واختباراتُ السياسة تعيد الراية إلى `false` صراحةً.
import 'dart:async';

import 'package:picpos_erp/domain/models/invoice_edit_policy.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  InvoiceEditPolicy.debugHonorOpenValue = true;
  await testMain();
}
