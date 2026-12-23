// HOME-1 (3) — قرارُ المالك «الكاشير على البيع السريع»: من تُخفي القائمةُ
// الجانبيةُ الرئيسيةَ عنه لا يقلع عليها ولو ملك صلاحيتها، في البدء وإعادة الحلّ.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'default_screen_boot_kit.dart';

void main() {
  testWidgets('«كاشير متقدم» على البيع السريع، و«محاسب» على الرئيسية', (
    tester,
  ) async {
    final home = AppScreen.dashboard.value;
    final pos = AppScreen.pos.value;

    // إعادةُ الحلّ يطلقها تغيّرُ المسموح، فلكلّ مستخدمٍ هنا قائمةٌ مختلفة.
    final container = await pumpMainScreen(
      tester,
      user: bootUser(2, 'كاشير متقدم'),
      allowed: (auth) => [
        home,
        pos,
        AppScreen.products.value,
        if (auth.user!.id == 3) AppScreen.inventory.value,
        if (auth.user!.id == 4) AppScreen.treasury.value,
      ],
    );
    final auth = container.read(authProvider.notifier) as BootAuthNotifier;

    expect(appShell(tester).currentIndex, pos, reason: 'البدء');

    auth.use(bootUser(3, 'كاشير متقدم'));
    await settleShell(tester);
    expect(appShell(tester).currentIndex, pos, reason: 'إعادة الحلّ');

    auth.use(bootUser(4, 'محاسب'));
    await settleShell(tester);
    expect(appShell(tester).currentIndex, home);

    await tearDownShell(tester);
  });
}
