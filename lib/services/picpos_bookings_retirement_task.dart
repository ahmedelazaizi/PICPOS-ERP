// مهمّةُ إقلاعٍ واحدة لتقاعد الحجوزات في PicPos (خارطة الشركة S2.2).
//
// الطاولةُ 🟣 `reserved` بلا طلبٍ مفتوحٍ كان يحرّرها حجزٌ يُحضَر أو يُلغى،
// ولن يأتي أيٌّ منهما بعد إخفاء الحجوزات: فتبقى «محجوزةً» بلا مخرجٍ سوى
// «تغيير الحالة» الذي لا يقبلها أصلاً (‏`TableSessionService.setTableStatus`
// تمنع الخروج من `reserved`). فتُعاد هنا إلى `available`.
//
// ما تفعله وما لا تفعله:
//  • تكتب بمسار الكتابة العاديّ (`updateTableStatus`) فتتزامن كأيّ تغييرٍ.
//  • **لا تمسّ صفوفَ `table_reservations`**: صُدِّرت في S1 وتبقى تاريخاً.
//  • متساويةُ الأثر: علَمٌ في `settings` يُختم بعد النجاح، والتشغيلُ الثاني
//    لا يفعل شيئاً. ولا يُختم العلَمُ حين لا تتقاعد الحجوزات (العلامةُ الأخرى).
//  • طاولةٌ عليها طلبٌ مفتوحٌ لا تُمسّ: الطلبُ هو حالتُها الحقيقيّة.

import '../core/config/picpos_bookings_retirement.dart';
import '../data/database/database.dart';
import '../domain/models/table_status.dart';

class PicposBookingsRetirementTask {
  PicposBookingsRetirementTask(
    this.db, {
    this.bookingsRetired = kBookingsRetired,
  });

  final AppDatabase db;

  /// معاملٌ كي يقيس الاختبارُ الفرعين (الثابتُ ثابتُ ترجمة).
  final bool bookingsRetired;

  /// يعيد عددَ الطاولات المحرَّرة (صفرٌ في التشغيل الثاني أو خارجَ PicPos).
  Future<int> run() async {
    if (!bookingsRetired) return 0;
    if (await db.getSettingValue(kBookingsRetirementTablesReleasedFlag) ==
        'true') {
      return 0;
    }

    final stuck = await (db.select(db.restaurantTables)
          ..where((t) => t.status.equals(TableStatus.reserved))
          ..where((t) => t.deletedAt.isNull()))
        .get();

    var released = 0;
    for (final table in stuck) {
      if (await db.getActiveOrderForTable(table.id) != null) continue;
      await db.updateTableStatus(table.id, TableStatus.available);
      await db.logActivity(
        userId: null,
        userName: 'system',
        action: 'table_status_change',
        entityType: 'table',
        entityId: table.id,
        description: 'تحريرُ ${table.name} من حالة «محجوزة» (تقاعد الحجوزات)',
        oldValue: TableStatus.reserved,
        newValue: TableStatus.available,
      );
      released++;
    }

    // الختمُ بعد النجاح لا قبله: فشلٌ في المنتصف يُعاد في الإقلاع التالي.
    await db.setSetting(kBookingsRetirementTablesReleasedFlag, 'true');
    return released;
  }
}
