// S2.2 — أسطحُ الواجهة المتقاعدة: قائمةُ إجراءات الطاولة وشريطُها، وبطاقةُ
// منتقي العميل، وزرُّ الحجوزات في شريط البيع السريع، وحوارُ حجز الطاولة.
//
// كلُّ ودجتٍ تقبل `bookingsRetired` (افتراضُه الحارسُ) فيُقاس الفرعان تحت أيّ
// علامة، وتُقاس القيمةُ الافتراضيّةُ بشرطٍ على `Brand.isPicPos`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/customer_picker_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/picpos_booking_view.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/domain/models/table_status.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_top_bar.dart';
import 'package:picpos_erp/presentation/screens/tables_screen.dart'
    show showTableReservationDialog;
import 'package:picpos_erp/presentation/screens/tables/widgets/table_actions_menu.dart';
import 'package:picpos_erp/presentation/shared_widgets/customer_picker/customer_picker_card.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/tables_action_rail.dart';

const _reserveLabel = 'حجز طاولة';

Widget _app(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: [
        currentUserPermissionsProvider.overrideWith(
          (ref) async => const [PermissionCodes.tablesReserve, 'system_admin'],
        ),
        ...overrides,
      ],
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );

Future<void> _pump(WidgetTester tester, Widget w,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(_app(w, overrides: overrides));
  await tester.pump();
  await tester.pump();
}

db.Party _party() => db.Party(
      id: 1,
      code: 'C-1',
      name: 'سارة أحمد',
      phone: '01011112222',
      address: 'المعادي',
      isCustomer: true,
      isSupplier: false,
      isDeliveryCompany: false,
      isFavorite: false,
      balance: 0,
      creditLimit: 0,
      paymentTermsDays: 0,
      earlyPaymentDiscountPct: 0,
      earlyPaymentDiscountDays: 0,
      fixedDiscount: 0,
      priceLevel: 'default',
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      isGlobal: true,
      isSystemDefault: false,
      rowVersion: 0,
    );

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: db.UserWithRole(
          user: db.User(
            id: 1,
            username: 'tester',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026, 1, 1),
            rowVersion: 1,
          ),
        ),
      );
}

void main() {
  group('قائمة إجراءات الطاولة', () {
    testWidgets('متقاعدةٌ ⇒ لا «حجز طاولة» وباقي الكبسات ظاهرة', (t) async {
      await _pump(
        t,
        TableActionsMenu(
          status: TableStatus.available,
          bookingsRetired: true,
          onSelected: (_) {},
        ),
      );
      expect(find.text(_reserveLabel), findsNothing);
      expect(find.text(tableActionLabels[TableAction.open]!), findsOneWidget);
    });

    testWidgets('غيرُ متقاعدةٍ ⇒ «حجز طاولة» كما كانت (العلامةُ الأخرى)',
        (t) async {
      await _pump(
        t,
        TableActionsMenu(
          status: TableStatus.available,
          bookingsRetired: false,
          onSelected: (_) {},
        ),
      );
      expect(find.text(_reserveLabel), findsOneWidget);
    });

    testWidgets('الافتراضُ يتبع العلامة', (t) async {
      await _pump(
        t,
        TableActionsMenu(status: TableStatus.available, onSelected: (_) {}),
      );
      expect(find.text(_reserveLabel),
          Brand.isPicPos ? findsNothing : findsOneWidget);
    });
  });

  group('شريط أفعال الطاولات', () {
    testWidgets('متقاعدةٌ ⇒ الزرُّ محذوفٌ لا معطَّل: سبعةُ أزرار', (t) async {
      await _pump(
        t,
        TablesActionRail(
          tableStatus: TableStatus.available,
          bookingsRetired: true,
          onAction: (_) {},
        ),
      );
      expect(find.text(_reserveLabel), findsNothing);
      expect(find.byType(OutlinedButton), findsNWidgets(railActions.length - 1));
    });

    testWidgets('غيرُ متقاعدةٍ ⇒ الثمانيةُ كما كانت', (t) async {
      await _pump(
        t,
        TablesActionRail(
          tableStatus: TableStatus.available,
          bookingsRetired: false,
          onAction: (_) {},
        ),
      );
      expect(find.text(_reserveLabel), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNWidgets(railActions.length));
    });
  });

  group('بطاقة منتقي العميل', () {
    List<Override> overrides({required void Function() onCountRead}) => [
          customerPickerPartyProvider.overrideWith((ref, id) async => _party()),
          customerReservationCountProvider.overrideWith((ref, id) async {
            onCountRead();
            return 3;
          }),
          partyReservationsProvider.overrideWith((ref, id) async => const []),
        ];

    testWidgets('متقاعدةٌ ⇒ لا شارةَ حجوزات ولا استعلامَ، والبطاقةُ باقية',
        (t) async {
      var reads = 0;
      await _pump(
        t,
        CustomerPickerCard(
          partyId: 1,
          snapshotName: 'سارة أحمد',
          onClear: () {},
          bookingsRetired: true,
        ),
        overrides: overrides(onCountRead: () => reads++),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('حجوزات'), findsNothing);
      expect(find.textContaining('الحجوزات'), findsNothing);
      expect(reads, 0, reason: 'لا قراءةَ بلا عرض');
      // المنتقي نفسُه يبقى: الاسمُ والرصيدُ ظاهران.
      expect(find.text('سارة أحمد'), findsOneWidget);
      expect(find.textContaining('الرصيد'), findsOneWidget);
    });

    testWidgets('غيرُ متقاعدةٍ ⇒ الشارةُ كما كانت (العلامةُ الأخرى)', (t) async {
      await _pump(
        t,
        CustomerPickerCard(
          partyId: 1,
          snapshotName: 'سارة أحمد',
          onClear: () {},
          bookingsRetired: false,
        ),
        overrides: overrides(onCountRead: () {}),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('الحجوزات: 3'), findsOneWidget);
    });
  });

  group('زرّ الحجوزات في شريط البيع السريع', () {
    List<Override> barOverrides() => [
          authProvider.overrideWith(_Auth.new),
          heldOrdersProvider.overrideWith((ref) => Stream.value(const [])),
          showHoldButtonInPOSProvider.overrideWith((ref) async => true),
          bookingsBoardProvider.overrideWith(
              (ref) => Stream.value(const <BookingBoardRow>[])),
        ];

    Future<void> pumpBar(WidgetTester t, {required bool retired}) async {
      t.view.physicalSize = const Size(1400, 200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['system_admin']),
          ...barOverrides(),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PicPosTopBar(
              onHeldOrders: () {},
              onBack: () {},
              onCloseShift: () {},
              onSwitchUser: () {},
              onBookings: () {},
              bookingsRetired: retired,
            ),
          ),
        ),
      ));
      await t.pump();
      await t.pump();
    }

    Future<void> dispose(WidgetTester t) async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('متقاعدةٌ ⇒ لا زرَّ حجوزات ولو مُرِّر onBookings', (t) async {
      await pumpBar(t, retired: true);
      expect(find.text('الحجوزات'), findsNothing);
      expect(find.textContaining('بانتظار التأكيد'), findsNothing);
      await dispose(t);
    });

    testWidgets('غيرُ متقاعدةٍ ⇒ الزرُّ كما كان', (t) async {
      await pumpBar(t, retired: false);
      expect(find.text('الحجوزات'), findsOneWidget);
      await dispose(t);
    });
  });

  group('حوار حجز الطاولة', () {
    db.RestaurantTable table() => db.RestaurantTable(
          id: 5,
          sectionId: 1,
          name: 'T5',
          capacity: 4,
          status: 'available',
          x: 0,
          y: 0,
          shape: 'square',
          lastStatusAt: DateTime(2026, 10, 18),
          isActive: true,
          createdAt: DateTime(2026, 10, 18),
          rowVersion: 0,
          rotation: 0,
        );

    Future<void> open(WidgetTester t, {required bool retired}) async {
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showTableReservationDialog(
                  context,
                  ref,
                  table(),
                  bookingsRetired: retired,
                ),
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('افتح'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
    }

    testWidgets('متقاعدةٌ ⇒ لا يُفتح الحوار', (t) async {
      await open(t, retired: true);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('غيرُ متقاعدةٍ ⇒ يُفتح كما كان', (t) async {
      t.view.physicalSize = const Size(1400, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await open(t, retired: false);
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });
}
