// POS-1/POS-3: سند قبض البيع السريع على جهاز عميل — متصلٌ فقط. المضيف خلف
// HTTP حقيقيّ على loopback يشغّل `postReceipt` نفسَه على قاعدةٍ مستقلّة.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_customer_receipt_button.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../scenarios/scenario_world.dart';
import '../support/unsent_outbox.dart';

class _AccountingOptions implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  Future<List<Account>> getAllAccounts() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true,
      userWithRole: UserWithRole(
        user: User(
            id: userId,
            username: 'scenario_user',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026),
            rowVersion: 1),
      ));
}

/// `down`: الطلب لا يبلغ المضيف. `lost`: المضيف يقيّد والردّ يضيع.
/// `reject`: رفضٌ نهائيّ. `up`: سليم.
class _Host {
  _Host(this.world);
  final ScenarioWorld world;
  late HttpServer server;
  var link = 'up';
  final bodies = <Map<String, dynamic>>[];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final handler = ApiDataHandler(world.db, {});
    unawaited(server.forEach((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (req.uri.path != '/api/receipts') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      bodies.add(jsonDecode(text) as Map<String, dynamic>);
      Future<void> drop() async =>
          (await req.response.detachSocket(writeHeaders: false)).destroy();
      if (link == 'down') return drop();
      var status = 403;
      var body = '{"error":"رفض المضيف التجريبيّ"}';
      if (link != 'reject') {
        // الجهاز المضيف لا يعترض كتاباته؛ العمليّة الواحدة تشارك العموميّات.
        final client = SyncInterceptor.instance;
        SyncInterceptor.instance = null;
        try {
          final res = await handler.postReceipt(shelf.Request(
              'POST', Uri.parse('http://host/api/receipts'),
              body: text, context: {ApiUserCtx.userIdKey: world.userId}));
          status = res.statusCode;
          body = await res.readAsString();
        } finally {
          SyncInterceptor.instance = client;
        }
      }
      if (link == 'lost') return drop();
      req.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(body);
      await req.response.close();
    }));
  }
}

const _offline = 'تعذّر الاتصال بالجهاز الرئيسي';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> run(
    WidgetTester tester,
    Future<void> Function(_Host host, ScenarioWorld client,
            Future<void> Function() save)
        scenario,
  ) async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late ScenarioWorld client;
    late _Host host;
    late Party customer;
    late SafeData drawer;
    await tester.runAsync(() async {
      client = await ScenarioWorld.create();
      final hostWorld = await ScenarioWorld.create();
      for (final w in [client, hostWorld]) {
        await w.grant(PermissionCodes.posCustomerReceipt);
        final id = await w.db.insertParty(PartiesCompanion.insert(
            name: 'عميل الشبكة',
            isCustomer: const Value(true),
            globalId: const Value('party-net-1')));
        if (w == client) customer = (await w.db.getPartyById(id))!;
      }
      host = _Host(hostWorld);
      await host.start();
      final s = (await client.db.getSafeById(client.cashSafeId))!;
      drawer = SafeData(
          id: s.id,
          name: s.name,
          safeType: s.safeType,
          balance: s.balance,
          isDefault: s.isDefault,
          isActive: s.isActive);
    });
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(client.db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance
        .setServerAddress('http://127.0.0.1:${host.server.port}');
    addTearDown(() {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
    });

    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(client.db),
      accountingServiceProvider
          .overrideWith((ref) => client.container.read(accountingServiceProvider)),
      accountingRepositoryProvider.overrideWithValue(_AccountingOptions()),
      authProvider.overrideWith(() => _SignedIn(client.userId)),
      isClientModeProvider.overrideWithValue(true),
      allPartiesProvider.overrideWith((ref) => Stream.value([customer])),
      scopedSafesProvider.overrideWith((ref) => Stream.value([drawer])),
      currentUserPermissionsProvider
          .overrideWith((ref) async => [PermissionCodes.posCustomerReceipt]),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate
        ],
        supportedLocales: [Locale('ar')],
        locale: Locale('ar'),
        home: Scaffold(
            body: Row(
                children: [Expanded(child: PicPosCustomerReceiptButton())])),
      ),
    ));

    Future<void> beat([int count = 25]) async {
      for (var i = 0; i < count; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await beat();
    // العميل المسجَّل المختار في السلّة يُسبَق اختياره في الحوار.
    final cart = container.read(cartControllerProvider.notifier);
    cart.state = cart.state.copyWith(selectedCustomerId: customer.id);
    await tester.tap(find.byKey(const Key('picpos_customer_receipt_button')));
    await beat();
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '50');
    await beat(10);

    await scenario(host, client, () async {
      // توست الخطأ السابق يختفي قبل المحاولة التالية.
      await tester.pump(const Duration(seconds: 8));
      await tester.tap(find.text('اعتماد السند'));
      await beat(100);
    });

    await tester.runAsync(() async {
      await host.server.close(force: true);
      await host.world.dispose();
      await client.dispose();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  Future<void> expectNothingOnClient(
      WidgetTester tester, ScenarioWorld client) async {
    await tester.runAsync(() async {
      expect(await client.db.select(client.db.safeTransactions).get(), isEmpty);
      expect(await unsentOutbox(client.db), isEmpty);
    });
  }

  testWidgets(
      'outage and lost reply: one voucher on the host, nothing written or '
      'queued on the client', (tester) async {
    await run(tester, (host, client, save) async {
      host.link = 'down';
      await save();
      expect(find.textContaining(_offline), findsOneWidget);
      expect(find.text('تم حفظ سند القبض بنجاح'), findsNothing);
      await expectNothingOnClient(tester, client);

      host.link = 'lost';
      await save();
      expect(find.textContaining(_offline), findsOneWidget);
      await expectNothingOnClient(tester, client);

      host.link = 'up';
      await save();
      expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
      await expectNothingOnClient(tester, client);

      expect(host.bodies, hasLength(3));
      expect({for (final b in host.bodies) b['globalId']}, hasLength(1));
      await tester.runAsync(() async {
        final rows =
            await host.world.db.select(host.world.db.safeTransactions).get();
        expect(rows.single.amount, 50);
        expect(rows.single.userId, host.world.userId);
      });
    });
  });

  testWidgets('a host rejection shows the host reason and leaves no local trace',
      (tester) async {
    await run(tester, (host, client, save) async {
      host.link = 'reject';
      await save();
      expect(find.textContaining('رفض المضيف التجريبيّ'), findsOneWidget);
      expect(find.text('تم حفظ سند القبض بنجاح'), findsNothing);
      await expectNothingOnClient(tester, client);
    });
  });
}
