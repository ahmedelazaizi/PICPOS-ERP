// فلتر استعلامات tool/owner_db/inspect_readonly.dart: SELECT/WITH و EXPLAIN QUERY PLAN فقط.
import 'package:flutter_test/flutter_test.dart';

import '../../tool/owner_db/inspect_readonly.dart';

void main() {
  test('يقبل select و with و explain query plan (بأي حالة أحرف ومسافات/أسطر)', () {
    expect(isAllowedInspectQuery('SELECT 1'), isTrue);
    expect(isAllowedInspectQuery('-- c\nwith x as (select 1) select * from x'), isTrue);
    expect(isAllowedInspectQuery('explain query plan SELECT 1'), isTrue);
    expect(isAllowedInspectQuery('EXPLAIN   QUERY\n PLAN  WITH x AS (SELECT 1) SELECT * FROM x'), isTrue);
  });

  test('يرفض كل ما عدا ذلك', () {
    expect(isAllowedInspectQuery('explain SELECT 1'), isFalse, reason: 'EXPLAIN بايتكود غير مسموح');
    expect(isAllowedInspectQuery('explain query plan DELETE FROM t'), isFalse);
    expect(isAllowedInspectQuery('explain query plan'), isFalse);
    expect(isAllowedInspectQuery('delete from t'), isFalse);
    expect(isAllowedInspectQuery('PRAGMA writable_schema=1'), isFalse);
    expect(isAllowedInspectQuery('selectx'), isFalse);
    expect(isAllowedInspectQuery('explainquery plan select 1'), isFalse);
  });
}
