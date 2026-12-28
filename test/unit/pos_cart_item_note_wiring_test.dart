// باج ملاحظة الكاشير — الحلقة كاملة من الديالوج للفاتورة المحفوظة.
//
// ── العطل ────────────────────────────────────────────────────────────────────
// الكاشير بيفتح «تعديل الصنف» في `PosScreenV2`، بيكتب ملاحظة، بيحفظ،
// والملاحظة بتتبخّر. `PosDialogs.showEditCartItem` بترجّع
// `CartItemEditData(price:, note:)` صح، لكن المستدعي في
// `pos_main_dialogs.dart` كان بيقرا `shouldDelete` و`price` **بس**
// ويرمي `note` في الأرض. مفيش نداء لـ`updateItemNote` خالص.
//
// ── ليه تلات اختبارات مش واحد ────────────────────────────────────────────────
// الملاحظة بتعدّي على تلات حلقات مستقلة، وكل واحدة انكسرت قبل كده أو ممكن
// تنكسر لوحدها:
//   (أ) نتيجة الديالوج → نداء `updateItemNote`  ← ده اللي كان مقطوع
//   (ب) `itemNote` اليدوي + المعدِّلات → نص `note` المركّب
//   (ج) نص `note` المركّب → سطر الفاتورة المحفوظ
// اختبار على (ب) لوحده كان هيفضل أخضر والباج شغّال، لأن (ب) مكسورش أصلاً.
//
// ── ليه دوال top-level مش اختبار ودجت ────────────────────────────────────────
// `_showEditItemDialog` جوه mixin على `ConsumerState<PosScreenV2>` — تركيبه
// يحتاج شاشة نقطة بيع كاملة على `AppDatabase.forTesting()` (مهلة ١٠ دقايق،
// نفس فخ Task 6a/7). فالخطوة اللي بتطبّق نتيجة الديالوج اتستخرجت لدالة
// top-level `applyCartItemEdit` والإنتاج بينادي نفسها بالظبط.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/modifier_selection_dialog.dart';

// ملاحظة (ع-3/B2): حُذفت المجموعة (أ) `applyCartItemEdit` مع ملفها الميت
// (`pos_main_dialogs.dart`، شاشة البيع القديمة التي لا يبلغها المستخدم). مسار
// PicPos لا يمرّ بها: `picpos_items_table.dart:333` ينادي
// `cart.updateItemNote(index, result.note)` مباشرة، وهذا النداء يحرسه
// `test/unit/cart_item_note_clearing_test.dart:111-141`. وتبقى (ب) و(ج) كما هما
// لأنهما تقيسان دوال حيّة (`composeCartItemNote` من `cart_note_helpers.dart`
// المصدَّر عبر `cart_controller.dart`، و`buildSalesLineCompanion`).
void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // (ب) التركيب: itemNote + المعدِّلات → نص note المركّب
  // ═════════════════════════════════════════════════════════════════════════
  group('composeCartItemNote — الملاحظة اليدوية ما بتمسحش المعدِّلات', () {
    SelectedModifier option(String group, String name) => SelectedModifier(
          itemId: 1,
          itemName: name,
          groupName: group,
          extraPrice: 0,
          isOption: true,
        );

    SelectedModifier addon(String name, double price) => SelectedModifier(
          itemId: 2,
          itemName: name,
          groupName: 'إضافات',
          extraPrice: price,
        );

    test('ملاحظة يدوية من غير معدِّلات', () {
      expect(composeCartItemNote(const [], 'بدون سكر'), '📝 بدون سكر');
    });

    test('المعدِّلات بتفضل قدّام الملاحظة اليدوية', () {
      expect(
        composeCartItemNote([option('الحجم', 'كبير'), addon('جبنة', 5)],
            'بدون سكر'),
        '(الحجم: كبير) | +جبنة 5.000 ${AppConstants.currencySymbolEn} | '
            '📝 بدون سكر',
      );
    });

    test('مسح الملاحظة اليدوية بيسيب المعدِّلات مكانها', () {
      expect(
        composeCartItemNote([option('الحجم', 'كبير')], null),
        '(الحجم: كبير)',
      );
    });

    test('لا معدِّلات ولا ملاحظة → null مش نص فاضي', () {
      expect(composeCartItemNote(const [], null), isNull);
      expect(composeCartItemNote(const [], ''), isNull);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // (ج) الترحيل: نص note المركّب → سطر الفاتورة المحفوظ
  // ═════════════════════════════════════════════════════════════════════════
  group('buildSalesLineCompanion — الملاحظة بتوصل لسطر الفاتورة', () {
    test('note المركّب بيتكتب في سطر الفاتورة زي ما هو', () {
      final note = composeCartItemNote(const [], 'بدون سكر');
      final line = SalesTransactionOrchestrator.buildSalesLineCompanion(
        item: CartItemEntity(
          productId: 7,
          productName: 'شاي',
          productCode: 'T01',
          quantity: 1,
          unitPrice: 10,
          itemNote: 'بدون سكر',
          note: note,
        ),
        netBeforeTax: 10,
        netTax: 0,
        netRate: 0,
      );
      expect(line.note.value, '📝 بدون سكر');
    });
  });
}
