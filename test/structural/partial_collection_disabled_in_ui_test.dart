// P4-ب1أ (قرار المالك 2026-11-27): التحصيل الجزئي للشيك معطَّل مؤقتاً حتى 202.
// لا زر في الواجهة يؤدي إليه، والدالة تُرفض في أول سطر (انظر
// test/unit/commercial_paper_p4b1a_test.dart للرفض الفعلي).
//
// حارس نصّي بحدّه الأدنى: يمنع عودة الزر إلى شاشة الأوراق دون إزالة هذا القرار.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('شاشة الأوراق لا تستدعي حوار التحصيل الجزئي من أي زر', () {
    final src =
        File('lib/presentation/screens/commercial_papers_screen.dart')
            .readAsStringSync();
    expect(src.contains('showPartialCollectionDialog('), isFalse,
        reason: 'التحصيل الجزئي معطَّل (قرار 2026-11-27) — لا زر يؤدي إليه');
  });

  test('DAO يرفض التحصيل الجزئي قبل أي كتابة', () {
    final src = File('lib/data/database/daos/commercial_papers_dao.dart')
        .readAsStringSync();
    final i = src.indexOf('Future<void> partialCollection(');
    expect(i, greaterThan(0));
    final body = src.substring(i, i + 600);
    expect(body.contains('kPartialCollectionDisabledMessage'), isTrue);
    expect(body.indexOf('throw Exception'), lessThan(body.indexOf('_cpPartialCollectionLegacy(')));
  });
}
