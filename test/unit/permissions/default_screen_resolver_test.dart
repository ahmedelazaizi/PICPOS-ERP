// HOME-1 (3) — الشاشة الأولى بعد الدخول، ومحلِّلُ القيم المخزَّنة للعرض.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/default_screen_resolver.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';

void main() {
  group('parseStoredScreen', () {
    test('ScreenId.name', () {
      expect(parseStoredScreen('salesInvoices'), 17);
      // الفهرس 61 (الحجوزات) حُذف نهائياً: قيمةٌ مخزَّنةٌ قديمةٌ تُهمَل لا تُرمى.
      expect(parseStoredScreen('bookings'), isNull);
    });

    test('المفاتيحُ القديمة الخمسة = أسماءُ ScreenId بنفس الفهارس', () {
      const legacy = {
        'pos': 1,
        'dashboard': 0,
        'tables': 3,
        'products': 4,
        'inventory': 8,
      };
      legacy.forEach((k, v) {
        expect(parseStoredScreen(k), v, reason: k);
        expect(ScreenId.values.byName(k).navigationIndex, v, reason: k);
      });
    });

    test('فهرسٌ رقمي', () {
      expect(parseStoredScreen('0'), 0);
      expect(parseStoredScreen(' 12 '), 12);
    });

    test('null/فارغ/غيرُ مفهوم ⇒ null', () {
      expect(parseStoredScreen(null), isNull);
      expect(parseStoredScreen(''), isNull);
      expect(parseStoredScreen('nonsense'), isNull);
    });
  });

  group('resolveDefaultScreenIndex', () {
    final cases = <(String, List<int>, int?)>[
      ('مدير: له الرئيسية', [0, 1, 3, 4, 8, 17], 0),
      ('له الرئيسية دون البيع', [0, 8], 0),
      ('بلا صلاحية الرئيسية ⇒ البيع السريع', [1, 4, 8], 1),
      ('البيع السريع ولو لم يكن أوّلَ القائمة', [3, 1], 1),
      ('بلا رئيسية ولا بيع ⇒ أوّلُ مسموح', [8, 4], 8),
      ('لا شاشاتِ ⇒ null (B-7)', [], null),
    ];
    for (final (name, allowed, expected) in cases) {
      test(name, () {
        expect(resolveDefaultScreenIndex(allowed), expected);
      });
    }

    final hidden = <(String, List<int>, int?)>[
      ('الرئيسيةُ مخفيّة ⇒ البيع السريع', [0, 1, 4], 1),
      ('مخفيّةٌ ولا بيعَ ⇒ أوّلُ مسموحٍ غيرِ مخفيّ', [0, 4, 8], 4),
      ('مخفيّةٌ ولا غيرَها ⇒ السلوكُ القائم', [0], 0),
      ('مخفيّةٌ ولا شاشاتِ ⇒ null', [], null),
    ];
    for (final (name, allowed, expected) in hidden) {
      test(name, () {
        expect(
          resolveDefaultScreenIndex(allowed, homeHidden: true),
          expected,
        );
      });
    }
  });
}
