// حجزُ الطاولة على الرئيسي والمستقلّ: تسجيلٌ وإلغاءٌ وغيابٌ وحضور. بلا عربونٍ ولا
// أثرٍ ماليّ. على الفرعي `RemoteTableBookingService`.
//
// الطاولةُ تُقفل قبل أيّ قراءةٍ يُبنى عليها قرار (`table_locks.dart`)، فلا يتداخل
// حجزان من جهازين.
import 'package:drift/drift.dart';

import '../core/i18n/tr.dart';
import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import '../domain/models/table_booking_rules.dart';
import '../domain/models/table_status.dart';
import 'table_booking_rows.dart';
import 'table_session_service.dart';
import 'tables_net/table_locks.dart';

/// ما يُدخَل لحجزٍ جديد.
class TableBookingDraft {
  const TableBookingDraft({
    required this.tableId,
    required this.guestName,
    required this.guestCount,
    required this.startsAt,
    required this.durationMin,
    this.partyId,
    this.phone,
    this.notes,
  });

  final int tableId;
  final String guestName;
  final int guestCount;
  final DateTime startsAt;
  final int durationMin;

  /// العميلُ المسجَّل إن كان الضيفُ مسجَّلاً.
  final int? partyId;
  final String? phone;
  final String? notes;
}

class TableBookingService {
  TableBookingService(this._db, {this.now = DateTime.now});

  final AppDatabase _db;

  /// الساعةُ التي تُقاس بها الحجوز.
  final DateTime Function() now;

  /// الحجوزُ المنتظرة، ويُعاد مع كلّ تغيير.
  Stream<List<TableBookingData>> watchWaiting() => (_db.select(
          _db.tableBookings)
        ..where((b) =>
            b.status.equals(TableBookingStatus.booked) & b.deletedAt.isNull())
        ..orderBy([
          (b) => OrderingTerm.asc(b.startsAt),
          (b) => OrderingTerm.asc(b.id),
        ]))
      .watch();

  Future<void> book(
    TableBookingDraft draft, {
    required int? userId,
    required String userName,
  }) async {
    final guest = draft.guestName.trim();
    if (guest.isEmpty) {
      throw TableTransitionException(tr('اسم الضيف مطلوب للحجز.'));
    }
    if (draft.guestCount < 1) {
      throw TableTransitionException(tr('عدد الضيوف واحد على الأقل.'));
    }
    if (draft.durationMin < 1 || draft.durationMin > kMaxBookingMinutes) {
      throw TableTransitionException(tr('مدة الحجز بين دقيقة ويوم كامل.'));
    }
    final window = TableBookingWindow(draft.startsAt, draft.durationMin);
    if (window.endedBy(now())) {
      throw TableTransitionException(tr('وقت الحجز مضى. اختر وقتاً قادماً.'));
    }
    await _db.transaction(() async {
      await _db.lockRestaurantTables([draft.tableId]);
      final table = await _table(draft.tableId);
      if (!table.isActive ||
          table.deletedAt != null ||
          table.status == TableStatus.outOfService) {
        throw TableTransitionException(
            tr('{p0} خارج الخدمة ولا تُحجز.', {'p0': table.name}));
      }
      await _expirePassed();
      await _requireFree(table, window);
      await _db.into(_db.tableBookings).insert(TableBookingsCompanion.insert(
            tableId: draft.tableId,
            partyId: Value(draft.partyId),
            guestName: guest,
            phone: Value(_text(draft.phone)),
            guestCount: Value(draft.guestCount),
            startsAt: draft.startsAt,
            durationMin: Value(draft.durationMin),
            notes: Value(_text(draft.notes)),
            createdBy: Value(userId),
            createdAt: Value(now()),
            globalId: Value(UuidV7.generate()),
          ));
      await _db.logActivity(
        userId: userId,
        userName: userName,
        action: 'table_booking',
        entityType: 'table',
        entityId: table.id,
        description: 'حجز ${table.name} باسم $guest — '
            '${draft.guestCount} ضيوف، ${draft.durationMin} دقيقة',
        newValue: draft.startsAt.toIso8601String(),
      );
    });
  }

  Future<void> cancelBooking({
    required int bookingId,
    required String reason,
    required int? userId,
    required String userName,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw TableTransitionException(tr('سبب إلغاء الحجز مطلوب.'));
    }
    await _end(bookingId, TableBookingStatus.cancelled,
        reason: why,
        action: 'table_booking_cancel',
        describe: (b, table) => 'إلغاء حجز ${b.guestName} على $table — $why',
        userId: userId,
        userName: userName);
  }

  /// مضى وقتُ الحجز ولم يحضر الضيف.
  Future<void> markNoShow({
    required int bookingId,
    required int? userId,
    required String userName,
  }) =>
      _end(bookingId, TableBookingStatus.noShow,
          action: 'table_booking_no_show',
          describe: (b, table) => 'لم يحضر ${b.guestName} — $table',
          userId: userId,
          userName: userName);

  /// حضر الضيوف: تُفتح جلسةٌ واحدةٌ على الطاولة باسم الحجز وعدد ضيوفه. يعيد رقمَ
  /// الطلب. ومن بكّر يُجلَس ما دامت الطاولةُ متاحةً وليست لحجزٍ آخر الآن.
  Future<int> seat({
    required int bookingId,
    required int? userId,
    required String userName,
    double taxRate = 0,
  }) =>
      _db.transaction(() async {
        final booking = await _lockWaiting(bookingId);
        final table = await _table(booking.tableId);
        final holder = await _db.currentBookingOf(table.id, now());
        if (holder != null && holder.id != booking.id) {
          throw TableTransitionException(tr(
              '{p0} محجوزة الآن باسم {p1}.',
              {'p0': table.name, 'p1': holder.guestName}));
        }
        final orderId = await TableSessionService(_db).openTable(
          tableId: table.id,
          guestCount: booking.guestCount,
          userId: userId,
          userName: userName,
          taxRate: taxRate,
        );
        // فتحُ الطاولة أثناء الحجز يختمه بنفسه؛ ويبقى من بكّر.
        final after = await _booking(bookingId);
        if (after.status == TableBookingStatus.booked) {
          await _db.seatBooking(after, orderId,
              tableName: table.name, userId: userId, userName: userName);
        }
        return orderId;
      });

  Future<void> _end(
    int bookingId,
    String status, {
    required String action,
    required String Function(TableBookingData booking, String table) describe,
    required int? userId,
    required String userName,
    String? reason,
  }) =>
      _db.transaction(() async {
        final booking = await _lockWaiting(bookingId);
        if (status == TableBookingStatus.noShow &&
            now().isBefore(booking.startsAt)) {
          throw TableTransitionException(
              tr('لم يحن وقت هذا الحجز بعد. ألغه إن اعتذر الضيف.'));
        }
        await _db.writeBooking(
            booking,
            TableBookingsCompanion(
                status: Value(status), cancelReason: Value(reason)));
        await _db.logActivity(
          userId: userId,
          userName: userName,
          action: action,
          entityType: 'table',
          entityId: booking.tableId,
          description: describe(booking, (await _table(booking.tableId)).name),
          oldValue: booking.status,
          newValue: status,
        );
      });

  /// يقفل طاولةَ الحجز ثم يعيده كما صار بعد القفل، منتظراً.
  Future<TableBookingData> _lockWaiting(int bookingId) async {
    await _db.lockRestaurantTables([(await _booking(bookingId)).tableId]);
    final booking = await _booking(bookingId);
    if (booking.status != TableBookingStatus.booked) {
      throw TableTransitionException(
          tr('لم يعد هذا الحجز منتظراً: حُسم من جهاز آخر.'));
    }
    return booking;
  }

  Future<void> _requireFree(
      RestaurantTable table, TableBookingWindow window) async {
    // الخروجُ من طلبٍ فارغٍ يعيد الطاولةَ متاحةً ويُبقي صفَّه: لا جلسةَ عليها.
    final serving = table.status != TableStatus.available &&
        table.status != TableStatus.reserved;
    for (final other in [
      ...await _db.waitingBookings(tableId: table.id),
      if (serving) ...await _seatedNow(table.id),
    ]) {
      if (!other.window.overlaps(window)) continue;
      throw TableTransitionException(tr(
          '{p0} محجوزة في هذا الوقت باسم {p1}. اختر وقتاً أو طاولة أخرى.',
          {'p0': table.name, 'p1': other.guestName}));
    }
    if (serving && window.covers(now())) {
      throw TableTransitionException(
          tr('على {p0} جلسة مفتوحة الآن.', {'p0': table.name}));
    }
  }

  /// حجزٌ حضر ضيوفُه وما زالت جلستُه مفتوحة: وقتُه لهم حتى نهايته.
  Future<List<TableBookingData>> _seatedNow(int tableId) async {
    final live = await _db.getActiveOrderForTable(tableId);
    if (live == null) return const [];
    return (_db.select(_db.tableBookings)
          ..where((b) =>
              b.tableOrderId.equals(live.id) &
              b.status.equals(TableBookingStatus.seated) &
              b.deletedAt.isNull()))
        .get();
  }

  Future<void> _expirePassed() async {
    final passed = [
      for (final b in await _db.waitingBookings())
        if (b.window.endedBy(now())) b.id,
    ];
    if (passed.isEmpty) return;
    await (_db.update(_db.tableBookings)..where((b) => b.id.isIn(passed)))
        .write(const TableBookingsCompanion(
            status: Value(TableBookingStatus.expired)));
  }

  Future<RestaurantTable> _table(int id) =>
      (_db.select(_db.restaurantTables)..where((t) => t.id.equals(id)))
          .getSingle();

  Future<TableBookingData> _booking(int id) =>
      (_db.select(_db.tableBookings)..where((b) => b.id.equals(id)))
          .getSingle();

  static String? _text(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
