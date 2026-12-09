// دعمُ إجراءات الشاشات ذات ScreenId (ج2/ج3): تحويلُ الإجراء إلى تعبئة،
// ونصُّ الفترة المفردة (asOf)، والرقائقُ بالحساب، وحجبُ الصلاحية المشروطة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_action_support.dart';
import 'package:picpos_erp/presentation/providers/screen_prefill.dart';

AssistantPeriod _period(AssistantPeriodKind k, DateTime from, DateTime to,
        String label) =>
    AssistantPeriod(kind: k, from: from, to: to, label: label);

void main() {
  final asOf = _period(AssistantPeriodKind.asOf, DateTime(2026, 3),
      DateTime(2026, 3, 31, 23, 59, 59), 'حتى 31/3/2026');
  final q1 = _period(AssistantPeriodKind.quarter, DateTime(2026),
      DateTime(2026, 3, 31, 23, 59, 59), 'الربع الأول 2026');

  test('asOf: تاريخٌ واحدٌ بلا مدى مُختلَق (بدايةُ الشهر لا تُعرَض)', () {
    expect(assistantPeriodText(asOf), 'حتى 31/3/2026');
    expect(assistantPeriodText(q1), 'الربع الأول 2026 (1/1/2026 — 31/3/2026)');
  });

  test('fromAction: الميزانية ⇒ asOf وtab بلا range', () {
    final p = ScreenPrefill.fromAction(AssistantAction(
        screenRef: 'financialStatements',
        label: 'x',
        tab: 'balanceSheet',
        period: asOf));
    expect(p.asOf, DateTime(2026, 3, 31, 23, 59, 59));
    expect(p.range, isNull);
    expect(p.tab, 'balanceSheet');
    expect(p.isEmpty, isFalse);
  });

  test('fromAction: قائمة الدخل ⇒ range وtab', () {
    final p = ScreenPrefill.fromAction(AssistantAction(
        screenRef: 'financialStatements',
        label: 'x',
        tab: 'incomeStatement',
        period: q1));
    expect(p.range!.start, DateTime(2026));
    expect(p.range!.end, DateTime(2026, 3, 31, 23, 59, 59));
    expect(p.asOf, isNull);
    expect(p.tab, 'incomeStatement');
  });

  test('fromAction: دفتر الأستاذ ⇒ accountQuery بالنص الخام مقصوصاً من الفراغ', () {
    final p = ScreenPrefill.fromAction(AssistantAction(
        screenRef: 'generalLedger',
        label: 'x',
        period: q1,
        account:
            const AssistantTextParam(raw: ' البنك الأهلي ', normalized: 'x')));
    expect(p.accountQuery, 'البنك الأهلي');
    expect(p.partyQuery, isNull);
  });

  test('إجراءٌ بلا أي معامل ⇒ تعبئةٌ فارغةٌ (يُفتح بلا طلب)', () {
    final p = ScreenPrefill.fromAction(
        const AssistantAction(screenRef: 'trialBalance', label: 'x'));
    expect(p.isEmpty, isTrue);
  });

  test('الرقائق: الحسابُ والفترةُ بتواريخ صريحة', () {
    final chips = assistantActionChips(AssistantAction(
        screenRef: 'generalLedger',
        label: 'x',
        period: q1,
        account: const AssistantTextParam(raw: 'الصندوق', normalized: 'x')));
    expect(chips.map((c) => c.id), ['period', 'account']);
    expect(chips[1].text, 'الحساب: الصندوق');
  });

  group('صلاحية الشاشة بلا موافقة مدير', () {
    const tb = AssistantAction(
        screenRef: 'trialBalance',
        label: 'x',
        requiresPermission: PermissionCodes.reportsView);
    const gl = AssistantAction(
        screenRef: 'generalLedger',
        label: 'x',
        requiresPermission: PermissionCodes.settingsView);

    test('ممنوحةٌ ⇒ لا حجب', () {
      expect(assistantActionBlockMessage(tb, [PermissionCodes.reportsView]),
          isNull);
      expect(assistantActionBlockMessage(gl, [PermissionCodes.settingsView]),
          isNull);
    });

    test('ناقصة ⇒ حجبٌ باسم الصلاحية', () {
      expect(assistantActionBlockMessage(gl, [PermissionCodes.reportsView]),
          contains('تحتاج صلاحية'));
    });

    test('مشروطةٌ (cond:) ⇒ حجبٌ ولو كانت ممنوحة بشرط', () {
      expect(
          assistantActionBlockMessage(tb, [
            PermissionCodes.reportsView,
            'cond:${PermissionCodes.reportsView}',
          ]),
          isNotNull);
    });
  });
}
