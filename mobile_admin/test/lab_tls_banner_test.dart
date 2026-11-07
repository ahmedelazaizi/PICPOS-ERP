import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('default onboarding does not advertise lab TLS pinning', (
    tester,
  ) async {
    await tester.pumpWidget(
      PicPosAdminApp(
        settings: PicPosAppSettings(),
        session: AdminSession(MemorySecretStore()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LAB TLS PIN ACTIVE'), findsNothing);
  });
}
