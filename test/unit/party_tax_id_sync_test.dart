// الرقم الضريبي للطرف لا يضيع في المزامنة (اكتمال الضريبة — الجزء 2).
//
// السحب (الخادم ⇒ العميل): `PartySyncStrategy.syncFromJson` يقرأ `taxId`.
// الدفع (العميل ⇒ الخادم): الحوارُ يضع `taxId` في حمولة `updateParty` وفي
// نداء `createParty`، والمعترِضُ يحمله، ومعالجُ الخادم يقرؤه — قياسٌ نصّيٌّ
// لأن المسار الحيّ يحتاج خادماً (نفسُ منهج `payment_terms_reaches_server_test`).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/sync/strategies/party_sync_strategy.dart';

String _read(String path) {
  final f = File(path);
  expect(f.existsSync(), isTrue, reason: 'الملفُّ «$path» اختفى');
  return f.readAsStringSync();
}

/// جسمُ النداء الذي يبدأ بـ[opening] حتى قوسه المغلِق.
String _call(String src, String opening) {
  final at = src.indexOf(opening);
  expect(at, greaterThan(-1), reason: 'لا نداء $opening');
  var depth = 0;
  for (var i = at + opening.length - 1; i < src.length; i++) {
    if (src[i] == '(') depth++;
    if (src[i] == ')' && --depth == 0) return src.substring(at, i + 1);
  }
  fail('نداءٌ بلا قوسِ إغلاق: $opening');
}

void main() {
  group('السحب: PartySyncStrategy', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    Map<String, dynamic> row({String? taxId, String modified = '2099-01-01'}) =>
        {
          'id': 4001,
          'globalId': 'g-tax-1',
          'name': 'مورد الضريبة',
          'taxId': taxId,
          'isCustomer': false,
          'isSupplier': true,
          'lastModifiedAt': '${modified}T00:00:00.000',
        };

    Future<Party?> byGlobal() => (db.select(db.parties)
          ..where((t) => t.globalId.equals('g-tax-1')))
        .getSingleOrNull();

    test('طرفٌ جديدٌ يصل برقمه الضريبي', () async {
      await PartySyncStrategy(db).syncFromJson({
        'parties': [row(taxId: '310123456')],
      });
      expect((await byGlobal())!.taxId, '310123456');
    });

    test('تحديثٌ لطرفٍ موجود يحمل الرقمَ الجديد', () async {
      final s = PartySyncStrategy(db);
      await s.syncFromJson({
        'parties': [row(taxId: '111')],
      });
      await s.syncFromJson({
        'parties': [row(taxId: '222')],
      });
      expect((await byGlobal())!.taxId, '222');
    });

    test('طرفٌ بلا رقم يبقى null', () async {
      await PartySyncStrategy(db).syncFromJson({
        'parties': [row()],
      });
      expect((await byGlobal())!.taxId, isNull);
    });
  });

  group('الدفع: الحوارُ والمعترِضُ والخادم', () {
    const dialog =
        'lib/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart';

    test('الحوارُ يمرّر taxId في المسارات الأربعة', () {
      final src = _read(dialog);
      expect(_call(src, 'ClientWriteInterceptor.createParty('),
          contains('taxId: taxId'),
          reason: 'وضع العميل: الإضافة تُسقط الرقم');
      expect(_call(src, 'ClientWriteInterceptor.updateParty('),
          contains("'taxId': taxId"),
          reason: 'وضع العميل: التعديل يُسقط الرقم');
      expect(_call(src, 'party.copyWith('), contains('taxId: Value(taxId)'),
          reason: 'سقوط التعديل المحلّيّ يمحو الرقم');
      expect(_call(src, 'PartiesCompanion.insert('),
          contains('taxId: Value(taxId)'),
          reason: 'مسار المستودع المحلّيّ يُسقط الرقم');
    });

    test('المعترِضُ والحمولةُ ومعالجُ الخادم يحملونه', () {
      expect(_read('lib/services/interceptor/cwi_core.dart'),
          contains('taxId: taxId'));
      expect(_read('lib/services/interceptor/cwi_commerce.dart'),
          contains("'taxId': taxId"));
      final api = _read('lib/services/api/api_party_handler.dart');
      expect(api, contains("taxId: Value(data['taxId'] as String?)"),
          reason: 'إنشاءُ الطرف على الخادم لا يقرأ الرقم');
      expect(api, contains("data['taxId'] as String? ?? party.taxId"),
          reason: 'تعديلُ الطرف على الخادم لا يقرأ الرقم');
    });
  });
}
