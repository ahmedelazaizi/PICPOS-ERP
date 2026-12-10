// تنبيهُ الاسم الحرّ (ب2): مطابِقٌ يُرجع عميلاً مسجَّلاً **واحداً** يطابق الاسمَ
// أو الهاتفَ الحرَّ مطابقةً تامّةً بعد التطبيع، أو لا شيء.
//   (أ) المنطقُ الخالص بمُنفِّذاتٍ مزيَّفة: الإعدادُ المطفأ ⇒ لا قراءةَ ولا استعلام،
//       عميلٌ حقيقيٌّ مختار ⇒ لا تنبيه، الخطأُ ⇒ لا شيء.
//   (ب) على قاعدةٍ حقيقية: اسمٌ تامّ، هاتفٌ تامّ، تطبيعُ الهمزة/التاء/الياء/التشكيل،
//       أكثرُ من مطابق، «عميل نقدي» النظاميّ، محذوف/غيرُ نشط، نطاقُ الفرع.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/walk_in_name_match_dao.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/walk_in_name_match_service.dart';

class _Fake {
  _Fake({this.setting = '1', this.cash = const {}, this.rows = const []});
  String? setting;
  Set<int> cash;
  List<WalkInCandidate> rows;
  Object? boom;
  int settingReads = 0, cashReads = 0, queries = 0;

  WalkInNameMatcher get matcher => WalkInNameMatcher(
        readSetting: (k) async {
          expect(k, kWalkInNameMatchPromptKey);
          settingReads++;
          return setting;
        },
        isCashParty: (id) async {
          cashReads++;
          return cash.contains(id);
        },
        candidates: (n, p) async {
          queries++;
          if (boom != null) throw boom!;
          return rows;
        },
      );
}

WalkInCandidate _c(int id, String name, [String? phone]) =>
    (id: id, name: name, phone: phone);

void main() {
  group('(أ) المنطق الخالص', () {
    test('مفتاحٌ مطفأ (غائب/0/نص آخر) ⇒ لا شيء ولا استعلام', () async {
      for (final v in <String?>[null, '0', 'no', '']) {
        final f = _Fake(setting: v, rows: [_c(1, 'أحمد')]);
        expect(await f.matcher.find(customerId: null, name: 'أحمد'), isNull);
        expect(f.queries, 0, reason: 'setting=$v');
      }
    });

    test('لا اسم ولا هاتف حرّ ⇒ لا قراءةَ إعدادٍ ولا استعلام', () async {
      final f = _Fake(rows: [_c(1, 'أحمد')]);
      for (final args in [(null, null), ('', '  '), ('   ', '123')]) {
        expect(await f.matcher.find(customerId: null, name: args.$1, phone: args.$2),
            isNull);
      }
      expect(f.settingReads, 0);
      expect(f.queries, 0);
    });

    test('مشغَّل + اسمٌ تامّ ⇒ استعلامٌ واحدٌ والمطابقُ الوحيد', () async {
      final f = _Fake(rows: [_c(7, 'أحمد علي', '01012345678')]);
      final m = await f.matcher.find(customerId: null, name: ' أحمد علي ');
      expect(m?.partyId, 7);
      expect(m?.name, 'أحمد علي');
      expect(f.queries, 1);
    });

    test('مطابقةٌ تامّة لا جزئية: «أحمد» لا يطابق «أحمد علي»', () async {
      final f = _Fake(rows: [_c(7, 'أحمد علي')]);
      expect(await f.matcher.find(customerId: null, name: 'أحمد'), isNull);
    });

    test('أكثرُ من مطابق ⇒ لا حوار؛ اسمٌ لعميلٍ وهاتفٌ لآخر ⇒ لا حوار', () async {
      final two = _Fake(rows: [_c(1, 'أحمد'), _c(2, 'احمد')]);
      expect(await two.matcher.find(customerId: null, name: 'أحمد'), isNull);
      final split = _Fake(rows: [
        _c(1, 'أحمد', '0100000001'),
        _c(2, 'سعيد', '01012345678'),
      ]);
      expect(
          await split.matcher
              .find(customerId: null, name: 'أحمد', phone: '01012345678'),
          isNull);
    });

    test('اسمٌ وهاتفٌ لنفس العميل ⇒ مطابقٌ واحد (لا يُعدّ مرّتين)', () async {
      final f = _Fake(rows: [_c(5, 'أحمد', '01012345678')]);
      final m = await f.matcher
          .find(customerId: null, name: 'أحمد', phone: '+20 101 234 5678');
      expect(m?.partyId, 5);
    });

    test('عميلٌ حقيقيٌّ مختار ⇒ لا تنبيه ولا استعلام؛ «نقدي» النظاميّ ⇒ يُعدّ بلا عميل',
        () async {
      final f = _Fake(cash: {9}, rows: [_c(1, 'أحمد')]);
      expect(await f.matcher.find(customerId: 3, name: 'أحمد'), isNull);
      expect(f.queries, 0);
      expect((await f.matcher.find(customerId: 9, name: 'أحمد'))?.partyId, 1);
      expect(f.queries, 1);
    });

    test('خطأٌ في القراءة/الاستعلام ⇒ لا شيء ولا استثناء (البيع لا ينهار)', () async {
      final f = _Fake(rows: [_c(1, 'أحمد')])..boom = StateError('db');
      expect(await f.matcher.find(customerId: null, name: 'أحمد'), isNull);
      final g = WalkInNameMatcher(
        readSetting: (_) async => throw StateError('x'),
        isCashParty: (_) async => false,
        candidates: (_, _) async => const [],
      );
      expect(await g.find(customerId: null, name: 'أحمد'), isNull);
    });
  });

  group('(ب) قاعدةٌ حقيقية', () {
    late AppDatabase db;
    var scope = <int>{};
    bool scoped = false;

    setUp(() async {
      db = AppDatabase.forTesting();
      scoped = false;
      scope = <int>{};
      await db.setSetting(kWalkInNameMatchPromptKey, '1');
    });
    tearDown(() => db.close());

    WalkInNameMatcher matcher() => WalkInNameMatcher.forDatabase(
          db,
          () async => scoped ? scope : null,
        );

    Future<int> party(
      String name, {
      String? phone,
      bool customer = true,
      bool active = true,
      bool deleted = false,
      bool global = true,
      String? branches,
    }) =>
        db.into(db.parties).insert(PartiesCompanion.insert(
              name: name,
              phone: Value(phone),
              isCustomer: Value(customer),
              isActive: Value(active),
              deletedAt: Value(deleted ? DateTime(2025) : null),
              isGlobal: Value(global),
              branchIds: Value(branches),
            ));

    test('اسمٌ تامٌّ ⇒ العميلُ؛ اسمٌ مختلفٌ ⇒ لا', () async {
      final id = await party('سعيد منصور');
      expect((await matcher().find(customerId: null, name: 'سعيد منصور'))?.partyId, id);
      expect(await matcher().find(customerId: null, name: 'سعيد'), isNull);
      expect(await matcher().find(customerId: null, name: 'سعيد منصورا'), isNull);
    });

    test('هاتفٌ تامٌّ بأيّ تنسيق ⇒ العميل؛ هاتفٌ آخر ⇒ لا', () async {
      final id = await party('عميل بالهاتف', phone: '01012345678');
      for (final p in ['01012345678', '+20 101 234 5678', '٠١٠١٢٣٤٥٦٧٨']) {
        expect((await matcher().find(customerId: null, phone: p))?.partyId, id,
            reason: p);
      }
      expect(await matcher().find(customerId: null, phone: '01012349999'), isNull);
    });

    test('تطبيعُ الهمزة والتاء المربوطة والياء والتشكيل', () async {
      final a = await party('أحمد');
      final f = await party('فاطمه');
      final m = await party('مصطفى');
      final k = await party('سليم');
      expect((await matcher().find(customerId: null, name: 'احمد'))?.partyId, a);
      expect((await matcher().find(customerId: null, name: 'إحمد'))?.partyId, a);
      expect((await matcher().find(customerId: null, name: 'فاطمة'))?.partyId, f);
      expect((await matcher().find(customerId: null, name: 'مصطفي'))?.partyId, m);
      expect((await matcher().find(customerId: null, name: 'سَلِيم'))?.partyId, k);
    });

    test('المخزَّنُ بتشكيلٍ/همزةٍ يُطابَق باسمٍ مجرَّد', () async {
      final id = await party('أَحْمَد');
      expect((await matcher().find(customerId: null, name: 'احمد'))?.partyId, id);
    });

    test('أكثرُ من مطابقٍ ⇒ لا حوار', () async {
      await party('خالد');
      await party('خالد');
      expect(await matcher().find(customerId: null, name: 'خالد'), isNull);
      await party('نادر', phone: '0101111111');
      await party('نادر', phone: '0102222222');
      expect(await matcher().find(customerId: null, name: 'نادر'), isNull);
    });

    test('شركةُ توصيلٍ (طلبات المزروعة) ليست عميلاً يُطابَق', () async {
      expect(await matcher().find(customerId: null, name: 'طلبات'), isNull);
    });

    test('«عميل نقدي» النظاميّ لا يُطابَق أبداً', () async {
      await db.ensureSystemCashParties();
      expect(await matcher().find(customerId: null, name: 'عميل نقدي'), isNull);
      final id = await party('عميل نقدي مختلف');
      expect(
          (await matcher().find(customerId: null, name: 'عميل نقدي مختلف'))?.partyId,
          id);
    });

    test('محذوفٌ أو غيرُ نشطٍ أو مورّدٌ فقط ⇒ لا', () async {
      await party('محذوف', deleted: true);
      await party('معطّل', active: false);
      await party('مورد فقط', customer: false);
      for (final n in ['محذوف', 'معطّل', 'مورد فقط']) {
        expect(await matcher().find(customerId: null, name: n), isNull, reason: n);
      }
    });

    test('نطاقُ فروع المستخدم: خارجَه ⇒ لا، داخلَه/عامّ ⇒ نعم، نطاقٌ فارغ ⇒ لا',
        () async {
      final b = await party('فرع ثالث', global: false, branches: '3,4');
      final g = await party('عامّ للجميع', global: true);
      scoped = true;
      scope = {1, 2};
      expect(await matcher().find(customerId: null, name: 'فرع ثالث'), isNull);
      expect((await matcher().find(customerId: null, name: 'عامّ للجميع'))?.partyId, g);
      scope = {4};
      expect((await matcher().find(customerId: null, name: 'فرع ثالث'))?.partyId, b);
      scope = {};
      expect(await matcher().find(customerId: null, name: 'عامّ للجميع'), isNull);
    });

    test('المفتاحُ مطفأ ⇒ لا مطابقة رغم وجود العميل', () async {
      await party('سامي');
      await db.setSetting(kWalkInNameMatchPromptKey, '0');
      expect(await matcher().find(customerId: null, name: 'سامي'), isNull);
    });
  });
}
