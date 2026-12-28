// MTOOL: «بدء التشغيل الفعلي» in the settings: the system administrator only,
// once, after a typed word.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/production_start_block.dart';
import 'package:picpos_erp/services/maintenance/production_start.dart';
import 'package:picpos_erp/services/network_service.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.signedIn);
  final UserWithRole signedIn;
  @override
  AuthState build() =>
      AuthState(isAuthenticated: true, userWithRole: signedIn);
}

void main() {
  late AppDatabase db;
  late User admin;

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    db = AppDatabase.forTesting();
    admin = await (db.select(db.users)..where((u) => u.username.equals('admin')))
        .getSingle();
  });
  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Future<Role> role(String name) =>
      (db.select(db.roles)..where((r) => r.name.equals(name))).getSingle();

  Future<void> open(WidgetTester t, String roleName) async {
    await t.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final signedIn = await t.runAsync(
        () async => UserWithRole(user: admin, role: await role(roleName)));
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(() => _SignedIn(signedIn!)),
      ],
      child: const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: ProductionStartBlock())),
        ),
      ),
    ));
    await _settle(t);
  }

  final button = find.descendant(
      of: find.byKey(const Key('production_start_row')),
      matching: find.text('إعلان بدء التشغيل'));

  testWidgets('declared once, then only its date is shown', (t) async {
    await open(t, 'مدير النظام');
    await t.tap(button);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'تشغيل فعلي');
    await t.pumpAndSettle();
    await t.tap(find.text('إعلان بدء التشغيل').last);
    await t.pumpAndSettle();
    await _settle(t);

    expect(find.byKey(const Key('production_started_text')), findsOneWidget);
    expect(find.byKey(const Key('production_start_row')), findsNothing);
    expect(await t.runAsync(() => productionStartedAt(db)), isNotNull);
  });

  testWidgets('another role does not see it', (t) async {
    await open(t, 'كاشير');
    expect(find.byKey(const Key('production_start_row')), findsNothing);
  });

  testWidgets('a client device does not show it', (t) async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    await open(t, 'مدير النظام');
    expect(find.byKey(const Key('production_start_row')), findsNothing);
  });
}

/// Lets the database answer, then draws the answer.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }
}
