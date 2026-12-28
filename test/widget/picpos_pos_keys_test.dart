import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart'
    show shouldKickDrawer;
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_pos_shortcuts.dart';

/// Guards the PicPos POS key map (طلب ٤).
///
/// The bottom shortcut bar was removed, and with it the on-screen labels that
/// used to document these keys. `picposShortcutLabels` is what replaced that
/// documentation, and `_PicPosPosScreenState._keyActions()` asserts its own key
/// set matches this map — so the two cannot drift without failing loudly.
///
/// This test pins the CONTENTS of that map. If someone rebinds a key they have
/// to change it here too, which is the point: the rebinding becomes a visible,
/// reviewed decision instead of a silent one.
void main() {
  group('picposShortcutLabels', () {
    test('covers exactly the documented keys', () {
      expect(
        picposShortcutLabels.keys.toSet(),
        {
          LogicalKeyboardKey.f1,
          LogicalKeyboardKey.f2,
          LogicalKeyboardKey.f3,
          LogicalKeyboardKey.f4,
          LogicalKeyboardKey.f5,
          LogicalKeyboardKey.f6,
          LogicalKeyboardKey.f7,
          LogicalKeyboardKey.f8,
          LogicalKeyboardKey.f9,
          LogicalKeyboardKey.f10,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.delete,
          LogicalKeyboardKey.escape,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp,
        },
      );
    });

    // جدولُ القسم ١٦ في الوثيقة المعتمدة (ق٥). F6 وF8 تغيّرا عمّا اعتاده
    // الكاشير: كانا تعديلَ السطر وحذفَه.
    test('the approved table: F6 holds, F8 discounts, Enter/Delete edit the line',
        () {
      final labels = picposShortcutLabels;
      expect(labels[LogicalKeyboardKey.f6], 'تعليق الفاتورة');
      expect(labels[LogicalKeyboardKey.f7], 'الفواتير المعلقة');
      expect(labels[LogicalKeyboardKey.f8], 'خصم الفاتورة');
      expect(labels[LogicalKeyboardKey.f10], 'مرتجع سريع');
      expect(labels[LogicalKeyboardKey.enter], 'تعديل السطر المحدَّد');
      expect(labels[LogicalKeyboardKey.delete], 'حذف السطر المحدَّد');
      expect(picposComboLabels.keys, ['Alt+V', 'Ctrl+Z']);
    });

    test('Esc no longer promises to cancel the invoice', () {
      expect(picposShortcutLabels[LogicalKeyboardKey.escape],
          isNot(contains('إلغاء الفاتورة')));
    });

    test('F3 is the last-invoice key, not print', () {
      // Printing moved inside «دفع» (طلب ١), so the old F3=طباعة binding had no
      // action left. It was rebound to «الفاتورة السابقة» rather than dropped,
      // so a cashier's muscle memory still lands on a print-related screen.
      expect(picposShortcutLabels[LogicalKeyboardKey.f3],
          'الفاتورة السابقة');
    });

    test('F4 documents that pay also prints and opens the drawer', () {
      // The merge is the whole of طلب ١; if this label ever loses the promise,
      // the docs stopped describing what the button does.
      final label = picposShortcutLabels[LogicalKeyboardKey.f4]!;
      expect(label, contains('دفع'));
      expect(label, contains('طباعة'));
      expect(label, contains('درج'));
    });

    test('F2 is a save without print; it opens the drawer on cash per policy',
        () {
      // Decision 2026-10-30: the label stays 'حفظ' (no print promise), but the
      // drawer is decided by `shouldKickDrawer` (cash / mixed-with-cash only,
      // gated by the `drawer` setting), independent of receipt printing.
      expect(picposShortcutLabels[LogicalKeyboardKey.f2], 'حفظ');
      const onPolicy = QuickSalePolicyValues({'pos_open_drawer_on_print': 'true'});
      expect(shouldKickDrawer(onPolicy, method: 'cash'), isTrue);
      expect(shouldKickDrawer(onPolicy, method: 'card'), isFalse);
    });

    test('every key has a non-empty Arabic label', () {
      for (final entry in picposShortcutLabels.entries) {
        expect(entry.value.trim(), isNotEmpty,
            reason: 'المفتاح ${entry.key} بلا تسمية');
      }
    });
  });
}
