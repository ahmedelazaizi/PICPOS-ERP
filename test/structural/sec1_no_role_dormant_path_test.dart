// SEC-1 (ن-18): تثبيتُ نصِّ المسار الخامد وتثبيتُ مسار إنشاء مدير النظام.
//
// المسارُ `roleId == null || roleId == 0` في `userGrantMode` لا يُبلَغ بسلوك:
// `userHasPermission` يرفض مَن لا دورَ فعليَّ له قبله (يثبته
// `test/integration/sec1_host_enforcement_test.dart` سلوكيّاً). فحارسُ هذا
// السطر نصّيّ: إن عاد «منحاً كاملاً» فهو ثغرةٌ نائمة تستيقظ يومَ يتغيّر الفحصُ
// السابق. وكذلك مسارُ إعادة ضبط مدير النظام: لا يُدرَج صفٌّ بلا `role_id`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('بلا دور فعليّ ⇒ none في userGrantMode، لا منح كامل', () {
    final src = _read('lib/data/database/permission_grant_mode.dart');
    final line = src
        .split('\n')
        .where((l) => l.contains('roleId == null || roleId == 0'))
        .toList();
    expect(line, hasLength(1), reason: 'سطرُ المسار الخامد يجب أن يبقى واحداً');
    expect(line.single.trim(),
        'if (roleId == null || roleId == 0) return kGrantModeNone;');
    expect(line.single, isNot(contains('grantAllow')));
  });

  test('فحصُ الصلاحية يرفض مَن لا دورَ فعليَّ له قبل المحلِّل', () {
    final src = _read('lib/data/database/daos/permissions_dao.dart');
    expect(
        RegExp(r'if \(!inputs\.hasEffectiveRole\(branchId\)\) return')
            .allMatches(src)
            .length,
        2,
        reason: 'userHasPermission و getUserPermissionCodes معاً');
  });

  test('إعادة ضبط مدير النظام لا تُدرج مستخدماً بلا role_id', () {
    final src = _read('lib/main.dart');
    final inserts = RegExp(r'INSERT INTO users \(([^)]*)\)', dotAll: true)
        .allMatches(src)
        .map((m) => m.group(1)!)
        .toList();
    expect(inserts, isNotEmpty);
    for (final columns in inserts) {
      expect(columns, contains('role_id'), reason: columns);
    }
  });

  test('كلُّ بذرةٍ تُدرج مستخدماً تحمل role_id', () {
    for (final path in [
      'lib/data/database/database_seeder.dart',
      'lib/data/database/database_seeder_postgres.dart',
    ]) {
      final src = _read(path);
      final inserts = RegExp(r'INSERT INTO users \(([^)]*)\)', dotAll: true)
          .allMatches(src)
          .map((m) => m.group(1)!)
          .toList();
      expect(inserts, isNotEmpty, reason: path);
      for (final columns in inserts) {
        expect(columns, contains('role_id'), reason: '$path: $columns');
      }
    }
  });
}
