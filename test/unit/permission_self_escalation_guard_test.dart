// P3-ب1 (schema 201 §3-ج): دالة منع التصعيد الذاتي النقية، بلا جدول.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_self_escalation_guard.dart';

EscalationActor actor({
  int id = 5,
  bool admin = false,
  Set<String> codes = const {'sales_view'},
}) =>
    EscalationActor(userId: id, isSystemAdmin: admin, effectiveCodes: codes);

void main() {
  test('001 (أ) المستخدم لا يمنح نفسه ولو كان يملك الكود', () {
    expect(
      () => assertNoSelfEscalation(
          actor(), const EscalationTarget(userId: 5), 'sales_view', 1),
      throwsA(isA<SelfEscalationException>()
          .having((e) => e.reason, 'reason', SelfEscalationReason.ownGrant)),
    );
  });

  test('002 (ب) لا يمنح أحدٌ كوداً لا يملكه هو', () {
    expect(
      () => assertNoSelfEscalation(
          actor(), const EscalationTarget(userId: 9), 'sales_delete', 1),
      throwsA(isA<SelfEscalationException>().having(
          (e) => e.reason, 'reason', SelfEscalationReason.notHeldByActor)),
    );
  });

  test('003 يمنح غيره كوداً يملكه', () {
    expect(
        checkNoSelfEscalation(
            actor(), const EscalationTarget(userId: 9), 'sales_view', 1),
        isNull);
  });

  test('004 مدير النظام مستثنى من (أ) ومن (ب)', () {
    final admin = actor(admin: true, codes: const {});
    expect(
        checkNoSelfEscalation(
            admin, const EscalationTarget(userId: 5), 'anything', null),
        isNull);
    expect(
        checkNoSelfEscalation(
            admin, const EscalationTarget(userId: 9), 'anything', 2),
        isNull);
  });

  test('005 (أ) تسبق (ب): الذات مرفوضة حتى لو غاب الكود', () {
    expect(
        checkNoSelfEscalation(
            actor(codes: const {}), const EscalationTarget(userId: 5), 'x', 1),
        SelfEscalationReason.ownGrant);
  });

  test('006 علامات cond: لا تُحسب منحاً للكود', () {
    expect(
        checkNoSelfEscalation(actor(codes: const {'cond:sales_delete'}),
            const EscalationTarget(userId: 9), 'sales_delete', 1),
        SelfEscalationReason.notHeldByActor);
  });
}
