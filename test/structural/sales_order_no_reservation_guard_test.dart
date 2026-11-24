// قرار الشركة 24/11/2026 (ب-1): طلب البيع لا يحجز مطلقاً. حارس بنيوي يمنع عودة
// `reserveStock` / `releaseStock` / `reserveStockForOrder` إلى lib (حُذفت ولا
// مستدعي لها). ولا يخلط بحجوزات الطاولات/التقسيم (`releaseReservation(s)`
// دوال أخرى ومسموحة).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('لا تعريف ولا نداء reserveStock/releaseStock/reserveStockForOrder في lib',
      () {
    final re = RegExp(r'\b(reserveStock|releaseStock|reserveStockForOrder)\s*\(');
    final hits = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final lines = e.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i].trimLeft();
        if (l.startsWith('//') || l.startsWith('///')) continue;
        if (re.hasMatch(l)) hits.add('${e.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty,
        reason: 'الحجز أُزيل بقرار الشركة 24/11/2026؛ التحقق عند الفاتورة');
  });

  test('مسارا اعتماد طلب البيع وتحويله لا يكتبان reserved_quantity', () {
    final src = File('lib/data/database/daos/sales_orders_dao.dart')
        .readAsStringSync();
    expect(src.contains('reservedQuantity'), isFalse);
    expect(src.contains('reserved_quantity'), isFalse);
  });

  test('شرط خصم البيع في المخزون باقٍ (آمن بعد التصفير)', () {
    final src = File('lib/data/database/daos/inventory_dao.dart')
        .readAsStringSync();
    expect(
        src.contains('(quantity - COALESCE(reserved_quantity, 0)) + \$quantity >= 0'),
        isTrue);
  });
}
