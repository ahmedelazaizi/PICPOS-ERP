// حوارُ «يوجد عميلٌ مسجَّلٌ بهذا الاسم/الهاتف» (ب2): «نعم» يُرجع معرّفَ العميل،
// «لا» أو إغلاقُ الحوار يمضي بلا عميل، ولا حوارَ بلا مطابق أو لبيعٍ غيرِ مسدَّد.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/walk_in_name_match_dao.dart';
import 'package:picpos_erp/data/providers/walk_in_name_match_provider.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/walk_in_match_prompt.dart';

void main() {
  late int queries;
  late List<WalkInCandidate> rows;
  late int? result;
  late bool done;

  Future<void> pump(WidgetTester t, {bool fullyPaid = true, int? customerId, bool on = true}) async {
    queries = 0;
    result = -1;
    done = false;
    await t.pumpWidget(ProviderScope(
      overrides: [
        walkInNameMatcherProvider.overrideWithValue(WalkInNameMatcher(
          readSetting: (_) async => on ? '1' : null,
          isCashParty: (_) async => false,
          candidates: (n, p) async {
            queries++;
            return rows;
          },
        )),
      ],
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () async {
                  result = await promptWalkInNameMatch(context, ref,
                      customerId: customerId,
                      name: 'أحمد',
                      phone: null,
                      fullyPaid: fullyPaid);
                  done = true;
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('go')));
    await t.pumpAndSettle();
  }

  testWidgets('مطابقٌ وحيد ⇒ حوارٌ بالاسم وزرّين، و«نعم» يُرجع المعرّف', (t) async {
    rows = [(id: 42, name: 'أحمد', phone: null)];
    await pump(t);
    expect(find.textContaining('يوجد عميل مسجَّل بهذا الاسم/الهاتف: أحمد'), findsOneWidget);
    expect(find.textContaining('هل تريد تسجيل الفاتورة عليه؟'), findsOneWidget);
    expect(find.text('لا، متابعة بلا عميل'), findsOneWidget);
    await t.tap(find.text('نعم، سجّلها عليه'));
    await t.pumpAndSettle();
    expect(done, isTrue);
    expect(result, 42);
  });

  testWidgets('«لا، متابعة بلا عميل» ⇒ null', (t) async {
    rows = [(id: 42, name: 'أحمد', phone: null)];
    await pump(t);
    await t.tap(find.text('لا، متابعة بلا عميل'));
    await t.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isNull);
  });

  testWidgets('الإغلاقُ بالنقر خارجَ الحوار ⇒ null (الافتراضُ الرفض)', (t) async {
    rows = [(id: 42, name: 'أحمد', phone: null)];
    await pump(t);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isNull);
  });

  testWidgets('أكثرُ من مطابق، أو لا مطابق ⇒ لا حوارَ ويمضي بلا عميل', (t) async {
    rows = [(id: 1, name: 'أحمد', phone: null), (id: 2, name: 'احمد', phone: null)];
    await pump(t);
    expect(find.text('نعم، سجّلها عليه'), findsNothing);
    expect(done, isTrue);
    expect(result, isNull);
    rows = [];
    await pump(t);
    expect(find.text('نعم، سجّلها عليه'), findsNothing);
    expect(result, isNull);
  });

  testWidgets('بيعٌ غيرُ مسدَّدٍ بالكامل ⇒ لا استعلامَ ولا حوار', (t) async {
    rows = [(id: 42, name: 'أحمد', phone: null)];
    await pump(t, fullyPaid: false);
    expect(queries, 0);
    expect(find.text('نعم، سجّلها عليه'), findsNothing);
    expect(result, isNull);
  });

  testWidgets('الإعدادُ مطفأ ⇒ لا استعلامَ ولا حوار؛ وعميلٌ حقيقيٌّ مختار ⇒ لا حوار',
      (t) async {
    rows = [(id: 42, name: 'أحمد', phone: null)];
    await pump(t, on: false);
    expect(queries, 0);
    expect(result, isNull);
    await pump(t, customerId: 5);
    expect(queries, 0);
    expect(result, isNull);
  });
}
