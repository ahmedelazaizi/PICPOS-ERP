// PicPos licence issuer: an internal desktop service tool. It makes no network
// calls, collects no analytics and never ships with the customer installer.
import 'package:flutter/material.dart';

import 'src/app_state.dart';
import 'src/ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = IssuerController(
    store: PrefsSettingsStore(),
    dialogs: PlatformFileDialogs(),
  );
  await controller.load();
  runApp(IssuerApp(controller: controller));
}
