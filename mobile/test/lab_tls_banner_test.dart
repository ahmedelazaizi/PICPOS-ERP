import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/state/app_controller.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('default pairing screen does not advertise lab TLS pinning', (
    tester,
  ) async {
    final controller = AppController(
      store: MemoryLocalStore(),
      api: FakeCloudApi(),
    );
    await controller.init();
    await tester.pumpWidget(PicposVanApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('LAB TLS PIN ACTIVE'), findsNothing);
  });
}
