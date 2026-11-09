// سجلُّ أزرار نقطة البيع (`kPosButtons`): المصدرُ الواحد للمفتاح والافتراضيّ
// والقفل — وقراءتُه الفعليّة من قاعدة البيانات عبر مزوّدات الظهور.
//
// ⚠️ اختبارُ المزوّدات يجري في `test()` عاديّ بقاعدة ذاكرةٍ حقيقيّة لا
// `testWidgets`: استعلامُ drift الحقيقيُّ لا يكتمل داخل `FakeAsync`.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/pos_button_visibility.dart';

/// المفاتيح القائمة قبل هذه الميزة — يجب أن تبقى كما هي (تنصيباتٌ قائمة).
const _legacyKeys = <PosButton, String>{
  PosButton.saveOnly: 'pos_show_save_only',
  PosButton.tax: 'show_tax_button_pos',
  PosButton.discount: 'show_discount_button_pos',
  PosButton.drawer: 'show_drawer_button_pos',
  PosButton.expense: 'show_expense_button_pos',
  PosButton.customer: 'pos_show_add_customer',
  PosButton.adhocCustomer: 'pos_show_adhoc_customer',
  PosButton.orderType: 'pos_show_order_type',
  PosButton.delivery: 'show_delivery_button',
  PosButton.quickReturn: 'show_return_button_pos',
  PosButton.exchange: 'show_exchange_button_pos',
  PosButton.hold: 'show_hold_button_pos',
  PosButton.offers: 'show_offers_button_pos',
  PosButton.keyboard: 'show_keyboard_button_pos',
};

/// المفاتيح الجديدة للأزرار التي لم تكن تُخفى.
const _newKeys = <PosButton, String>{
  PosButton.lastInvoice: 'pos_show_last_invoice_button',
  PosButton.previousInvoices: 'pos_show_previous_invoices_button',
  PosButton.noInvoiceReturn: 'pos_show_no_invoice_return_button',
  PosButton.clearCart: 'pos_show_clear_cart_button',
  PosButton.invoiceEdit: 'pos_show_invoice_edit_button',
  PosButton.invoiceReprint: 'pos_show_invoice_reprint_button',
  PosButton.kitchenPrint: 'pos_show_kitchen_print_button',
};

void main() {
  group('سجلّ الأزرار', () {
    test('كلُّ قيمةٍ من PosButton مسجَّلةٌ مرّةً واحدة بالضبط', () {
      final ids = kPosButtons.map((s) => s.id).toList();
      expect(ids.toSet(), PosButton.values.toSet());
      expect(ids.length, PosButton.values.length);
    });

    test(
      'المفاتيح فريدة وكلُّها بصيغة show_/pos_show_ والمقفولُ بلا مفتاح',
      () {
        final keys = [
          for (final s in kPosButtons)
            if (s.settingKey != null) s.settingKey!,
        ];
        expect(keys.toSet().length, keys.length, reason: 'مفتاحٌ مكرَّر');
        for (final k in keys) {
          expect(
            RegExp(r'^(show_\w+_button(_pos)?|pos_show_\w+)$').hasMatch(k),
            isTrue,
            reason: k,
          );
        }
        for (final s in kPosButtons.where((s) => s.locked)) {
          expect(s.settingKey, isNull, reason: s.labelAr);
        }
      },
    );

    test('المفاتيحُ القائمة لم تتغيّر والجديدةُ بالأسماء المتفق عليها', () {
      for (final e in {..._legacyKeys, ..._newKeys}.entries) {
        expect(posButtonSpec(e.key).settingKey, e.value, reason: '${e.key}');
      }
      // لا زرَّ غيرَ مقفولٍ خارج القائمتين.
      final covered = {..._legacyKeys.keys, ..._newKeys.keys};
      final unlockedIds = kPosButtons
          .where((s) => !s.locked)
          .map((s) => s.id)
          .toSet();
      expect(unlockedIds, covered);
    });

    test('المقفولات: دفع، حفظ وطباعة، إغلاق الوردية — وحدَها', () {
      final locked = kPosButtons.where((s) => s.locked).map((s) => s.id);
      expect(locked.toSet(), {
        PosButton.pay,
        PosButton.saveAndPrint,
        PosButton.shiftClose,
      });
    });

    test('الاستبدال لواجهة PicPos فقط (الكلاسيكيّة لا تعرضه)', () {
      expect(posButtonSpec(PosButton.exchange).layouts, {PosLayout.picpos});
      expect(
        posButtonsFor(PosLayout.classic).map((s) => s.id),
        isNot(contains(PosButton.exchange)),
      );
      expect(
        posButtonsFor(PosLayout.picpos).map((s) => s.id),
        contains(PosButton.exchange),
      );
    });

    test('زرُّ أمر الشغل غيرُ مسجَّل (لا زرَّ له في أيّ واجهة)', () {
      expect(
        kPosButtons.map((s) => s.settingKey),
        isNot(contains('show_work_order_button')),
      );
    });
  });

  group('القيم الافتراضيّة', () {
    test(
      'كلُّ زرٍّ غيرِ مقفولٍ ظاهرٌ افتراضيّاً (عدا التوصيل التابع للميزة)',
      () {
        for (final s in kPosButtons.where((s) => !s.locked)) {
          final shown = isPosButtonVisible(s, null);
          if (s.id == PosButton.delivery) {
            expect(shown, isFalse, reason: 'ميزةُ التوصيل مطفأة افتراضيّاً');
          } else {
            expect(shown, isTrue, reason: '${s.id}');
          }
        }
      },
    );

    test('التوصيل: الافتراضيُّ يتبع ميزة التوصيل حين لا قيمةَ مخزَّنة', () {
      final s = posButtonSpec(PosButton.delivery);
      expect(isPosButtonVisible(s, null, deliveryFeatureEnabled: true), isTrue);
      expect(
        isPosButtonVisible(s, null, deliveryFeatureEnabled: false),
        isFalse,
      );
      // والقيمةُ المخزَّنة تغلب الميزة في الاتجاهين.
      expect(isPosButtonVisible(s, 'true'), isTrue);
      expect(
        isPosButtonVisible(s, 'false', deliveryFeatureEnabled: true),
        isFalse,
      );
    });

    test("'false' يُخفي و'true' يُظهر وأيّ قيمةٍ أخرى تُظهر (توافقٌ قديم)", () {
      final s = posButtonSpec(PosButton.previousInvoices);
      expect(isPosButtonVisible(s, 'false'), isFalse);
      expect(isPosButtonVisible(s, 'true'), isTrue);
      expect(isPosButtonVisible(s, ''), isTrue);
    });

    test("المقفول ظاهرٌ دائماً ولو خُزِّن 'false'", () {
      for (final s in kPosButtons.where((s) => s.locked)) {
        expect(isPosButtonVisible(s, 'false'), isTrue, reason: s.labelAr);
        expect(isPosButtonVisible(s, null), isTrue, reason: s.labelAr);
      }
    });
  });

  group('مزوّدات الظهور تقرأ القاعدة وتستعمل السجلّ', () {
    late AppDatabase db;

    ProviderContainer containerFor({bool deliveryFeature = false}) =>
        ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            posButtonDeliveryDefaultProvider.overrideWithValue(deliveryFeature),
          ],
        );

    // قاعدةٌ واحدةٌ للملفّ (drift يحذّر من تعدّد النسخ). الحالةُ الفارغة أوّلاً
    // ثمّ تُكتَب القيم — ترتيبُ الحالات هنا مقصود.
    setUpAll(() => db = AppDatabase.forTesting());

    test('قاعدةٌ فارغة: كلُّ مزوّدٍ يطابق الافتراضيَّ في السجلّ', () async {
      final container = containerFor();
      addTearDown(container.dispose);
      for (final e in kPosButtonVisibilityProviders.entries) {
        final spec = posButtonSpec(e.key);
        final value = await container.read(e.value.future);
        expect(
          value,
          isPosButtonVisible(spec, null),
          reason: 'مزوّد ${e.key} لا يطابق افتراضيّ السجلّ',
        );
      }
    });

    test(
      'التوصيل في الشاشة والإعدادات: افتراضيّ واحد (ميزة مفعّلة → ظاهر)',
      () async {
        final container = containerFor(deliveryFeature: true);
        addTearDown(container.dispose);
        expect(await container.read(showDeliveryButtonProvider.future), isTrue);
        expect(
          await container.read(
            posButtonVisibleProvider(PosButton.delivery).future,
          ),
          isTrue,
        );
      },
    );

    test("تخزينُ 'false' يُخفي كلَّ زرٍّ عبر مزوّده، و'true' يعيده", () async {
      for (final e in kPosButtonVisibilityProviders.entries) {
        final key = posButtonSpec(e.key).settingKey!;
        await db.saveSettings({key: 'false'});
        var container = containerFor(deliveryFeature: true);
        expect(
          await container.read(e.value.future),
          isFalse,
          reason: '$key=false لم يُخفِ ${e.key}',
        );
        container.dispose();

        await db.saveSettings({key: 'true'});
        container = containerFor();
        expect(
          await container.read(e.value.future),
          isTrue,
          reason: '$key=true لم يُظهر ${e.key}',
        );
        container.dispose();
      }
    });

    test('كلُّ زرٍّ غيرِ مقفولٍ له مزوِّد في الخريطة المشتركة', () {
      final mapped = kPosButtonVisibilityProviders.keys.toSet();
      final unlocked = kPosButtons
          .where((s) => !s.locked)
          .map((s) => s.id)
          .toSet();
      expect(mapped, unlocked);
    });
  });
}
