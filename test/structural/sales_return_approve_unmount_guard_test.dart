// «اعتماد» مرتجع المبيعات يجب أن يختم المسودة حتى لو أُغلقت الشاشة أثناء الترحيل.
//
// العطبُ المقيس عند المالك: الترحيلُ نجح (سند SRET + قيد) لكنّ الشاشة أُغلقت قبل
// نافذة النجاح فأعاد `processReturn` القيمة false، فلم تُختم المسودة (بقيت
// «مسودة» بجانب مرتجعٍ معتمد = صفّان لمرتجعٍ واحد) ثم رمى `ref.invalidate`
// «Using ref when a widget is unmounted». حارسٌ على المصدر لأنّ الحالة تحتاج
// إغلاقَ شاشةٍ في منتصف الترحيل.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final logic = File(
          'lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');
  final drafts = File(
          'lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_drafts.dart')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');

  test('processReturn لا يعيد false بعد نجاح الترحيل إن أُغلقت الشاشة', () {
    final afterSuccess = logic.substring(logic.indexOf('if (success && mounted) {'));
    final end = afterSuccess.indexOf('Future<void> _printReturnReceipt');
    final body = afterSuccess.substring(0, end);
    expect(body.contains('if (!mounted) return false;'), isFalse);
    expect('if (!mounted) return success;'.allMatches(body).length, 2);
  });

  test('approveReturn يلتقط المستودع والحاوية قبل الترحيل ولا يستعمل ref بعده', () {
    final start = drafts.indexOf('Future<void> approveReturn() async {');
    final body = drafts.substring(start);
    final post = body.indexOf('await processReturn(');
    final after = body.substring(post);
    expect(body.substring(0, post).contains('final repo = ref.read(returnDraftsRepositoryProvider);'), isTrue);
    expect(after.contains('ref.read('), isFalse);
    expect(after.contains('ref.invalidate('), isFalse);
  });
}
