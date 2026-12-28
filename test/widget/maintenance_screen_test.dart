// MTOOL: preview, typed word, then the run; and the notice that is always there.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/presentation/maintenance/maintenance_app.dart';
import 'package:picpos_erp/presentation/maintenance/maintenance_screen.dart';
import 'package:picpos_erp/services/admin/data_wipe_service.dart';
import 'package:picpos_erp/services/maintenance/maintenance_log.dart';

const _notice =
    'حذف فواتير صادرة بفترة محددة وإعادة ترقيمها غير متاح: يُعد تلاعباً بالفترات ومخالفة قانونية. البديل: إقفال السنة المالية وأرشفتها وبدء تسلسل جديد';

class _FakeService extends DataWipeService {
  _FakeService(super.db, this.preview);
  final WipeResult preview;
  final List<MaintenanceOperation> runs = [];

  @override
  Future<List<MaintenanceLogEntry>> log() async => const [];
  @override
  Future<WipeResult> previewMaintenance(MaintenanceOperation op) async => preview;
  @override
  Future<WipeResult> runMaintenance(MaintenanceOperation op) async {
    runs.add(op);
    return const WipeResult.success({'sales_invoices': 7}, backupPath: 'backup.db');
  }
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  Future<_FakeService> open(WidgetTester t, WipeResult preview) async {
    await t.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final service = _FakeService(db, preview);
    await t.pumpWidget(MaintenanceApp(home: MaintenanceScreen(service: service)));
    await t.pumpAndSettle();
    return service;
  }

  Finder startOf(MaintenanceOperation op) => find.descendant(
      of: find.byKey(Key('maintenance_${op.name}')),
      matching: find.byType(OutlinedButton));

  testWidgets('five operations, the notice, and no date range', (t) async {
    await open(t, const WipeResult.success({}));
    expect(find.text(_notice), findsOneWidget);
    for (final op in MaintenanceOperation.values) {
      expect(startOf(op), findsOneWidget, reason: op.name);
    }
    expect(find.byType(DateRangePickerDialog), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the counts are shown and only the typed word runs it', (t) async {
    final service = await open(
        t, const WipeResult.success({'sales_invoices': 7}, warnings: ['تنبيه']));
    await t.tap(startOf(MaintenanceOperation.deleteSales));
    await t.pumpAndSettle();
    expect(find.textContaining('فواتير البيع ومرتجعاتها: 7'), findsOneWidget);
    expect(find.textContaining('تنبيه'), findsOneWidget);

    await t.tap(find.text('نفّذ'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(service.runs, isEmpty);

    await t.enterText(find.byType(TextField), 'حذف المبيعات');
    await t.pumpAndSettle();
    await t.tap(find.text('نفّذ'));
    await t.pumpAndSettle();
    expect(service.runs, [MaintenanceOperation.deleteSales]);
    expect(find.textContaining('backup.db'), findsOneWidget);
  });

  testWidgets('a refusal is explained and nothing is asked', (t) async {
    final service = await open(t, const WipeResult.failure('سبب الرفض'));
    await t.tap(startOf(MaintenanceOperation.zeroData));
    await t.pumpAndSettle();
    expect(find.text('سبب الرفض'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(service.runs, isEmpty);
  });

  testWidgets('a tool that cannot start says why', (t) async {
    await t.pumpWidget(MaintenanceApp.blocked('أغلق PicPos'));
    await t.pumpAndSettle();
    expect(find.text('أغلق PicPos'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
