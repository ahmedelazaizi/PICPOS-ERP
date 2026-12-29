// رأسُ الطلب وحجزُ الطاولة: الخدمتان، وحجوزُ الشاشة، وهل يعرفهما الرئيسي.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/table_status.dart';
import '../../services/table_booking_service.dart';
import '../../services/table_booking_rows.dart';
import '../../services/table_session_meta_service.dart';
import '../../services/tables_net/branch_table_gateway.dart';
import '../../services/tables_net/host_tables_feature.dart';
import '../../services/tables_net/remote_table_desk_services.dart';
import '../../services/write_router.dart';
import 'providers.dart';

export '../../domain/models/table_booking_rules.dart';
export '../../services/table_booking_rows.dart' show BookingWindowOf;
export '../../services/table_booking_service.dart' show TableBookingDraft;
export '../database/database.dart' show TableBookingData;

final tableSessionMetaServiceProvider =
    Provider<TableSessionMetaService>((ref) {
  ref.watch(tableHostBroadcastProvider);
  return RemoteTableSessionMetaService(ref.watch(databaseProvider));
});

/// ساعةُ الحجوز على الشاشات؛ يبدّلها الاختبار.
final tableBookingClockProvider =
    Provider<DateTime Function()>((_) => DateTime.now);

final tableBookingServiceProvider = Provider<TableBookingService>((ref) {
  ref.watch(tableHostBroadcastProvider);
  return RemoteTableBookingService(ref.watch(databaseProvider),
      now: ref.watch(tableBookingClockProvider));
});

/// هل يقبل الرئيسي أوامرَ `tables_host_v2`؟ الرئيسي والمستقلّ: نعم. والفرعي يسأل
/// رئيسيَّه كلَّ نصف دقيقة، وبلا جوابٍ: لا، فتختفي الأزرار.
final tablesHostV2Provider = FutureProvider.autoDispose<bool>((ref) async {
  if (!BranchTableGateway.isBranch) return true;
  final again = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(again.cancel);
  return hostServesTablesV2();
});

/// الحجزُ معروضٌ هنا؟ متصفّحُ المدير لا يقرأ جدولَ الحجوز (اسمُ الضيف وهاتفُه).
final tableBookingsEnabledProvider = Provider.autoDispose<bool>((ref) =>
    !WriteRouter.isWebClient &&
    (ref.watch(tablesHostV2Provider).value ?? false));

final _waitingBookingsProvider =
    StreamProvider.autoDispose<List<TableBookingData>>(
        (ref) => ref.watch(tableBookingServiceProvider).watchWaiting());

/// `طاولة ← حجوزُها المنتظرة`، الأقربُ أوّلاً، بلا ما مضت مدّتُه.
Map<int, List<TableBookingData>> watchTableBookings(WidgetRef ref) {
  if (!ref.watch(tableBookingsEnabledProvider)) return const {};
  final now = ref.watch(tableBookingClockProvider)();
  final byTable = <int, List<TableBookingData>>{};
  for (final b in ref.watch(_waitingBookingsProvider).value ??
      const <TableBookingData>[]) {
    if (!b.window.endedBy(now)) (byTable[b.tableId] ??= []).add(b);
  }
  return byTable;
}

/// [tables] بحالتها المعروضة في هذه اللحظة: المتاحةُ أثناء حجزها محجوزة.
List<RestaurantTable> withBookedStatus(
  List<RestaurantTable> tables,
  Map<int, List<TableBookingData>> bookings,
  DateTime now,
) =>
    [
      for (final t in tables)
        if (t.status == TableStatus.available &&
            (bookings[t.id]?.any((b) => b.heldAt(now)) ?? false))
          t.copyWith(status: TableStatus.reserved)
        else
          t,
    ];
