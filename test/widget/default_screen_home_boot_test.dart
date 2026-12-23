// HOME-1 (3) — على `MainScreen` الحقيقيّة: بلا صلاحية الرئيسية يُفتح البيعُ
// السريع مهما خُزِّن، ولا تسحبه الرئيسيةُ لاحقاً عند «وضع المدير» أو بعد تنقّلٍ
// من القائمة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'default_screen_boot_kit.dart';

void main() {
  testWidgets('بائعٌ بلا الرئيسية يقلع على البيع السريع ولا يُسحب منه', (
    tester,
  ) async {
    final pos = AppScreen.pos.value;
    final home = AppScreen.dashboard.value;
    final products = AppScreen.products.value;

    final container = await pumpMainScreen(
      tester,
      user: bootUser(2, 'بائع'),
      allowed: (auth) => [if (auth.isElevated) home, pos, products],
    );

    expect(appShell(tester).currentIndex, pos);

    // «وضع المدير» قبل أيّ تنقّل: تظهر الرئيسيةُ ضمن المسموح ولا يُنقَل إليها.
    container
        .read(authProvider.notifier)
        .elevate(bootUser(1, 'مدير النظام'));
    await settleShell(tester);
    expect(appShell(tester).currentIndex, pos);
    container.read(authProvider.notifier).dropElevation();
    await settleShell(tester);

    // تنقّلٌ من القائمة ثم تغيّرُ الصلاحيات: يبقى حيث اختار.
    appShell(tester).onNavigate(products);
    await settleShell(tester);
    container
        .read(authProvider.notifier)
        .elevate(bootUser(1, 'مدير النظام'));
    await settleShell(tester);
    container.read(authProvider.notifier).dropElevation();
    await settleShell(tester);
    expect(appShell(tester).currentIndex, products);

    await tearDownShell(tester);
  });
}
