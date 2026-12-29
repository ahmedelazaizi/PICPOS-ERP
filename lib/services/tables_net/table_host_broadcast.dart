// ما يكتبه الرئيسي من واجهته لا يمرّ بالمسارات فلا يبثّه أحد، فلا يراه الفرعي إلا
// عند الاستطلاع. هنا يُبثّ كلُّ تغييرٍ في جداول الطاولات على قاعدة الرئيسي.
//
// أوامرُ الشبكة تُبثّ من مساراتها أيضاً؛ والفرعي يجمع الإشارات المتقاربة في سحبٍ
// واحد.
import 'dart:async';

import 'package:drift/drift.dart';

import '../../data/database/database.dart';
import '../api/api_handler_base.dart';
import '../network_service.dart';
import 'table_wire.dart';

StreamSubscription<void> broadcastHostTableWrites(AppDatabase db) => db
        .tableUpdates(TableUpdateQuery.onAllTables([
          db.restaurantTables,
          db.tableOrders,
          db.tableOrderItems,
          db.tableOrderPayments,
          db.workOrders,
          db.workOrderItems,
          db.tableBookings,
        ]))
        .listen((updates) {
      if (!NetworkService.instance.isServer) return;
      for (final table in {for (final u in updates) u.table}) {
        if (kTableNetTables.contains(table)) {
          ApiHandlerBase.notifyTableChangedFromAdmin(table);
        }
      }
    });
