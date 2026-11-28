// P5-أ (ق-م7): الدوال النقية لمنع الاعتماد الذاتي لطلب البيع.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/self_approval.dart';

void main() {
  test('isSelfApproval: المنشئ هو الفاعل فقط؛ المجهول لا يُعدّ اعتماداً ذاتياً', () {
    expect(isSelfApproval(7, 7), isTrue);
    expect(isSelfApproval(7, 8), isFalse);
    expect(isSelfApproval(null, 7), isFalse, reason: 'منشئ مجهول (طلب قديم)');
    expect(isSelfApproval(7, null), isFalse, reason: 'فاعل مجهول');
    expect(isSelfApproval(null, null), isFalse);
  });

  test('normalizeSelfApprovalReason: يقصّ، ويرفض الفارغ وما فوق 500 حرف', () {
    expect(normalizeSelfApprovalReason('  مدير وحيد في المتجر  '), 'مدير وحيد في المتجر');
    expect(normalizeSelfApprovalReason(null), isNull);
    expect(normalizeSelfApprovalReason('   '), isNull);
    expect(normalizeSelfApprovalReason('س' * 500), isNotNull);
    expect(normalizeSelfApprovalReason('س' * 501), isNull);
  });

  test('الثوابت: مفتاح التدقيق والإجراء ورمز الرفض', () {
    expect(kSelfApprovalFieldKey, 'self_approval');
    expect(kSelfApprovalAction, 'so_self_approval');
    expect(kSelfApprovalForbiddenCode, 'self_approval_forbidden');
  });
}
