// «افتح كشف حساب …» (ب2 + ج1): الدوالُّ الخالصة — رقائقُ المرشّحات، منعُ الإجراء
// بصلاحيةٍ مشروطة، إشعارُ الفتح، تحويلُ الإجراء إلى ScreenPrefill، ومطابقةُ
// الطرف المُطبَّعة، وعبورُ التعبئة في طلب التقرير (`_consumePending`).
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_action_support.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/party_assistant_match.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/providers/screen_prefill.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

AssistantPeriod _custom() => AssistantPeriod(
      kind: AssistantPeriodKind.custom,
      from: DateTime(2026, 10, 1),
      to: DateTime(2026, 12, 9, 23, 59, 59),
      label: '1/10/2026 — 9/12/2026',
    );

AssistantAction _cust({
  AssistantPeriod? period,
  String? party = 'عميل نقدي',
  List<String> ignored = const [],
  String? perm = PermissionCodes.customersView,
}) =>
    AssistantAction(
      screenRef: 'reports',
      label: 'افتح كشف حساب العميل: 1/10/2026 — 9/12/2026',
      reportCategoryId: 'customers',
      reportId: 'cust_statement',
      requiresPermission: perm,
      period: period ?? _custom(),
      party: party == null
          ? null
          : AssistantTextParam(raw: party, normalized: party),
      partyKind: 'customer',
      ignored: ignored,
    );

void main() {
  setUp(pendingPicposReport.clear);

  group('رقائق المرشّحات', () {
    test('الفترة المخصّصة بتواريخها الصريحة والطرفُ بنوعه', () {
      final chips = assistantActionChips(_cust());
      expect(chips.map((c) => c.id), ['period', 'party']);
      expect(chips[0].text, 'الفترة: 1/10/2026 — 9/12/2026');
      expect(chips[1].text, 'العميل: عميل نقدي');
    });

    test('المورد يُسمّى «المورد»', () {
      final a = AssistantAction(
        screenRef: 'reports',
        label: 'x',
        reportId: 'sup_statement',
        party: const AssistantTextParam(raw: 'النور', normalized: 'النور'),
        partyKind: 'supplier',
      );
      expect(assistantActionChips(a).single.text, 'المورد: النور');
    });

    test('فترةٌ مسمّاة تُعرَض مع تواريخها صريحةً دائماً', () {
      final today = AssistantPeriod(
        kind: AssistantPeriodKind.today,
        from: DateTime(2026, 3, 18),
        to: DateTime(2026, 3, 18, 23, 59, 59),
        label: 'اليوم',
      );
      final month = AssistantPeriod(
        kind: AssistantPeriodKind.lastMonth,
        from: DateTime(2026, 2, 1),
        to: DateTime(2026, 2, 28, 23, 59, 59),
        label: 'الشهر الماضي',
      );
      expect(assistantPeriodText(today), 'اليوم (18/3/2026)');
      expect(assistantPeriodText(month), 'الشهر الماضي (1/2/2026 — 28/2/2026)');
    });

    test('بلا فترة ولا طرف ⇒ لا رقائق؛ والمُهمَل يُذكر', () {
      final a = AssistantAction(
        screenRef: 'reports',
        label: 'x',
        reportId: 'r',
        ignored: const ['product', 'period'],
      );
      expect(assistantActionChips(a), isEmpty);
      expect(assistantIgnoredNote(a),
          'فُهم ولم يُطبَّق في هذه الشاشة: الصنف، الفترة');
      expect(assistantIgnoredNote(_cust()), isNull);
    });
  });

  group('صلاحية المدخل بلا موافقة مدير', () {
    final name = 'تحتاج صلاحية «';
    test('ممنوحةٌ بلا شرط ⇒ لا منع', () {
      expect(
          assistantActionBlockMessage(_cust(), [PermissionCodes.customersView]),
          isNull);
    });

    test('🔴 ممنوحةٌ لكن مشروطةٌ (cond:) ⇒ ممنوعٌ بنصٍّ صريح', () {
      final msg = assistantActionBlockMessage(_cust(), [
        PermissionCodes.customersView,
        'cond:${PermissionCodes.customersView}',
      ]);
      expect(msg, isNotNull);
      expect(msg, startsWith(name));
      expect(msg, endsWith('» — يمنحها مدير النظام.'));
    });

    test('🔴 غيرُ ممنوحةٍ أصلاً ⇒ ممنوع', () {
      expect(assistantActionBlockMessage(_cust(), const ['reports_view']),
          isNotNull);
    });

    test('مديرُ النظام يتجاوز غيرَ الحرج', () {
      expect(assistantActionBlockMessage(_cust(), const ['system_admin']),
          isNull);
    });

    test('بلا requiresPermission ⇒ لا منع', () {
      expect(assistantActionBlockMessage(_cust(perm: null), const []), isNull);
    });

    test('assistantHasUnconditional يرفض المشروط ويقبل غيره', () {
      expect(assistantHasUnconditional(['a'], 'a'), isTrue);
      expect(assistantHasUnconditional(['a', 'cond:a'], 'a'), isFalse);
      expect(assistantHasUnconditional(['b'], 'a'), isFalse);
    });
  });

  group('إشعار الفتح', () {
    test('«فُتح كشف حساب العميل · الفترة: … · العميل: …»', () {
      expect(assistantOpenedNotice(_cust()),
          'فُتح كشف حساب العميل · الفترة: 1/10/2026 — 9/12/2026 · العميل: عميل نقدي');
    });

    test('بلا مرشّحات ⇒ «فُتح …» فقط', () {
      final a = AssistantAction(
          screenRef: 'reports', label: 'افتح تقرير المبيعات', reportId: 'r');
      expect(assistantOpenedNotice(a), 'فُتح تقرير المبيعات');
    });

    test('النوعُ (ب) = reportId غيرُ فارغ', () {
      expect(assistantActionIsReportEntry(_cust()), isTrue);
      expect(
          assistantActionIsReportEntry(
              const AssistantAction(screenRef: 'reports', label: 'x')),
          isFalse);
    });
  });

  group('ScreenPrefill.fromAction', () {
    test('المدى والطرف ونوعُه كما كُتبت (الخام لا المُطبَّع)', () {
      final p = ScreenPrefill.fromAction(_cust(party: 'أحمد السيّد'));
      expect(p.range!.start, DateTime(2026, 10, 1));
      expect(p.range!.end, DateTime(2026, 12, 9, 23, 59, 59));
      expect(p.partyQuery, 'أحمد السيّد');
      expect(p.partyKind, 'customer');
      expect(p.source, 'assistant');
      expect(p.asOf, isNull);
    });

    test('بلا فترة وطرف ⇒ حقولٌ فارغة', () {
      final p = ScreenPrefill.fromAction(const AssistantAction(
          screenRef: 'reports', label: 'x', reportId: 'r'));
      expect(p.range, isNull);
      expect(p.partyQuery, isNull);
    });

    test('asOf لا يصير مدىً', () {
      final a = AssistantAction(
        screenRef: 'reports',
        label: 'x',
        period: AssistantPeriod(
          kind: AssistantPeriodKind.asOf,
          from: DateTime(2026, 3, 18),
          to: DateTime(2026, 3, 18, 23, 59, 59),
          label: 'حتى 18/3/2026',
        ),
      );
      final p = ScreenPrefill.fromAction(a);
      expect(p.range, isNull);
      expect(p.asOf, DateTime(2026, 3, 18, 23, 59, 59));
    });
  });

  group('مطابقة الطرف المُطبَّعة', () {
    bool m(String name, String q, {String? code, String? phone}) =>
        assistantPartyMatches(name: name, code: code, phone: phone, query: q);

    test('الهمزات والألف', () {
      expect(m('أحمد محمد', 'احمد'), isTrue);
      expect(m('احمد محمد', 'أحمد'), isTrue);
      expect(m('إبراهيم', 'ابراهيم'), isTrue);
    });
    test('التاء المربوطة والياء والتشكيل', () {
      expect(m('مؤسسة النور', 'مؤسسه'), isTrue);
      expect(m('مصطفى', 'مصطفي'), isTrue);
      expect(m('أَحْمَد', 'احمد'), isTrue);
    });
    test('«عميل نقدي» وترتيبُ الكلمات والحالة', () {
      expect(m('عميل نقدي', 'عميل نقدي'), isTrue);
      expect(m('نقدي عميل', 'عميل نقدي'), isTrue);
      expect(m('ABC Trading', 'abc'), isTrue);
    });
    test('الكودُ والهاتف', () {
      expect(m('س', 'P-9', code: 'p-9'), isTrue);
      expect(m('س', '0100', phone: '01001234'), isTrue);
    });
    test('لا مطابقة', () {
      expect(m('أحمد', 'زيدان'), isFalse);
      expect(m('أحمد', '   '), isFalse);
    });
  });

  group('طلب التقرير يحمل التعبئة (_consumePending)', () {
    final prefill = ScreenPrefill(
      range: DateTimeRange(
          start: DateTime(2026, 10, 1), end: DateTime(2026, 12, 9)),
      partyQuery: 'عميل نقدي',
    );

    test('التعبئةُ تصل في الطلب كما كُتبت', () {
      pendingPicposReport.request(
          categoryId: 'customers', reportId: 'cust_statement', prefill: prefill);
      final got = pendingPicposReport.take()!;
      expect(got.prefill, same(prefill));
      expect(got.reportId, 'cust_statement');
    });

    test('بلا تعبئة ⇒ الطلبُ كما كان تماماً', () {
      pendingPicposReport.request(categoryId: 'sales', reportId: 'sales_main');
      expect(pendingPicposReport.take()!.prefill, isNull);
    });

    test('المدخلُ ينادي actionWith مع التعبئة، وإلا action()', () {
      final calls = <String>[];
      PicposReportEntry entry({bool withPrefill = true}) => PicposReportEntry(
            id: 'e',
            title: 't',
            subtitle: 's',
            action: () => calls.add('action'),
            actionWith: withPrefill
                ? (p) => calls.add('with:${p.partyQuery}')
                : null,
          );
      entry().open(prefill);
      entry().open(null);
      entry(withPrefill: false).open(prefill);
      expect(calls, ['with:عميل نقدي', 'action', 'action']);
    });
  });
}
