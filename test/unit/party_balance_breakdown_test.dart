// الأرقامُ الثلاثة لرصيد الطرف + مجموعةُ حالات الورقة «غير المحصّلة» (P4-أ).
//
// اصطلاحُ الإشارة المقروءُ من الكود: `parties.balance` **السالبُ = دائنٌ للعميل**
// (`adjustPartyBalance(partyId, -amount)` عند استلام الشيك/القبض).
//
// قرارُ المالك (2026-11-27): المتاحُ للاستخدام = الدائنُ كلُّه؛ المتاحُ للاسترداد
// = max(0، الدائن − غير المحصّل). والمظهَّر (endorsed) غيرُ محصّلٍ حتى تأكيدٍ يدويّ.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/party_balance_breakdown.dart';

void main() {
  group('partyBalanceBreakdown — الأمثلةُ الحاسمة', () {
    test('دائن 1000 منها شيك غير محصّل 400 ⇒ (1000، 400، 600)', () {
      final b = partyBalanceBreakdown(
        balance: -1000,
        uncollectedAmounts: const [250, 150],
      );
      expect(b.balance, -1000);
      expect(b.credit, 1000.000);
      expect(b.uncollected, 400.000);
      expect(b.uncollectedCount, 2);
      expect(b.availableForRefund, 600.000);
      expect(b.availableForUse, 1000.000, reason: 'الاستخدامُ لا يُطرح منه');
    });

    test('دائن 300 وغير محصّل 400 ⇒ المتاحُ للاسترداد 0 لا سالباً', () {
      final b = partyBalanceBreakdown(
        balance: -300,
        uncollectedAmounts: const [400],
      );
      expect(b.availableForRefund, 0.000);
      expect(b.availableForUse, 300.000);
    });

    test('رصيدٌ مدين ⇒ المتاحُ للاسترداد 0 والاستخدام 0', () {
      final b = partyBalanceBreakdown(
        balance: 500,
        uncollectedAmounts: const [400],
      );
      expect(b.credit, 0.000);
      expect(b.availableForRefund, 0.000);
      expect(b.availableForUse, 0.000);
      expect(b.uncollected, 400.000, reason: 'غير المحصّل يُعرض ولو كان مدينا');
    });

    test('بلا أوراق ⇒ المتاحُ للاسترداد = الدائنُ كلُّه', () {
      final b = partyBalanceBreakdown(balance: -750.5, uncollectedAmounts: const []);
      expect(b.uncollected, 0.000);
      expect(b.uncollectedCount, 0);
      expect(b.availableForRefund, 750.500);
    });

    test('رصيدٌ صفريّ بلا أوراق ⇒ أصفار', () {
      final b = partyBalanceBreakdown(balance: 0, uncollectedAmounts: const []);
      expect(b.availableForRefund, 0.000);
      expect(b.availableForUse, 0.000);
    });
  });

  group('التقريبُ بثلاث خانات (JOD)', () {
    test('مبالغُ بكسورٍ عشريّةٍ لا تتراكم خطأً ثنائيّاً', () {
      // 0.1 + 0.2 = 0.30000000000000004 بالفاصلة العائمة.
      final b = partyBalanceBreakdown(
        balance: -1.0,
        uncollectedAmounts: const [0.1, 0.2],
      );
      expect(b.uncollected, 0.300);
      expect(b.availableForRefund, 0.700);
    });

    test('تقريبُ الخانة الرابعة إلى ثلاث', () {
      final b = partyBalanceBreakdown(
        balance: -10.12349,
        uncollectedAmounts: const [2.0006],
      );
      expect(b.credit, 10.123);
      expect(b.uncollected, 2.001);
      expect(b.availableForRefund, 8.122);
    });
  });

  group('حالاتُ الورقة الواردة غير المحصّلة — مجموعةٌ ثابتةٌ واحدة', () {
    test('المجموعةُ بالضبط (من commercial_papers_dao وقرار 5)', () {
      expect(kUncollectedChequeStatuses, {
        'pending',
        'in_portfolio',
        'deposited',
        'deposited_for_collection',
        'endorsed',
        'partially_cashed',
      });
    });

    test('المحصّلُ والمرتدُّ والملغى والمُعاد لا تدخل', () {
      for (final s in ['cashed', 'collected', 'bounced', 'cancelled', 'returned']) {
        expect(isUncollectedChequeStatus(s), isFalse, reason: s);
      }
    });

    test('المظهَّر يدخل (القرار 5)', () {
      expect(isUncollectedChequeStatus('endorsed'), isTrue);
    });

    test('«partial_collected» ليست حالة (سطرُ تاريخٍ فقط)', () {
      expect(isUncollectedChequeStatus('partial_collected'), isFalse);
    });
  });
}
