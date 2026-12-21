// `suggestBranchCode` (WIZ-2 / T2): اقتراحُ رمز الفرع للعرض فقط، بالقاعدة نفسها
// التي يطبّقها `BranchesDao.insertBranchWithDefaultCode` (أوّل 3 أحرف كبيرة إن
// كانت A-Z/0-9، وإلا `B<id>`). وحارسٌ يربط الدالةَ بنصّ القاعدة في الـDAO كي لا
// تنجرفا، ويثبت أنّ الاقتراح لا يلمس العقد (لا استيراد من الكاتب ولا المتحكّم).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_branch_code_hint.dart';

void main() {
  group('suggestBranchCode', () {
    test('اسمٌ عربيّ ⇒ B1 (أو B<nextId>)', () {
      expect(suggestBranchCode('الفرع الرئيسي'), 'B1');
      expect(suggestBranchCode('عمّان'), 'B1');
      expect(suggestBranchCode('عمّان', nextId: 7), 'B7');
    });

    test('اسمٌ لاتينيّ ⇒ أوّل 3 أحرف كبيرة بعد حذف المسافات', () {
      expect(suggestBranchCode('Main Branch'), 'MAI');
      expect(suggestBranchCode('main'), 'MAI');
      expect(suggestBranchCode('A B C D'), 'ABC');
      expect(suggestBranchCode('  Irbid  '), 'IRB');
    });

    test('اسمٌ أقصر من 3 أحرف يبقى كما هو بحروفٍ كبيرة', () {
      expect(suggestBranchCode('hq'), 'HQ');
      expect(suggestBranchCode('x'), 'X');
    });

    test('أرقامٌ لاتينيّة مسموحة؛ والرموز والحروف غير اللاتينيّة تُسقط إلى B<id>', () {
      expect(suggestBranchCode('1st Branch'), '1ST');
      expect(suggestBranchCode('B-2'), 'B1'); // «-» ليست A-Z/0-9
      expect(suggestBranchCode('Éclair'), 'B1');
      expect(suggestBranchCode('A فرع'), 'B1'); // الأحرف الثلاثة الأولى مختلطة
    });

    test('اسمٌ فارغ أو مسافاتٌ فقط ⇒ لا اقتراح', () {
      expect(suggestBranchCode(''), '');
      expect(suggestBranchCode('   '), '');
    });

    test('الحدُّ الأقصى 3 أحرف فلا يتجاوز حدَّ عمود branches.code (10)', () {
      expect(suggestBranchCode('ABCDEFGHIJKLMNOP').length, lessThanOrEqualTo(3));
    });

    test('نتيجةٌ حتميّة (الدالة خالصة)', () {
      expect(suggestBranchCode('Main Branch'), suggestBranchCode('Main Branch'));
    });
  });

  test('القاعدة مطابقةٌ لنصّ BranchesDao.insertBranchWithDefaultCode', () {
    final dao =
        File('lib/data/database/daos/branches_dao.dart').readAsStringSync();
    expect(dao, contains("replaceAll(' ', '')"));
    expect(dao, contains('compactName.runes.take(3)'));
    expect(dao, contains(r"RegExp(r'^[A-Z0-9]{1,3}$')"));
    expect(dao, contains(r": 'B$id'"));
  });

  test('الملف لا يستورد عقد الإنهاء ولا المتحكّم (عرضٌ فقط)', () {
    final src = File(
      'lib/presentation/screens/first_run/first_run_branch_code_hint.dart',
    ).readAsStringSync();
    expect(src, isNot(contains('first_run_controller')));
    expect(src, isNot(contains('first_run_finish')));
    expect(src, isNot(contains('import ')));
  });
}
