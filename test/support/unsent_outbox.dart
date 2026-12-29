import 'package:picpos_erp/data/database/database.dart';

/// ما ينتظر الإرسال أو رُفض. ما قبله الرئيسي يبقى صفّاً `synced` ليُعاد منه إن
/// استُعيدت عليه نسخة (`sent_ledger.dart`)، وليس «في الطابور».
Future<List<SyncOutboxItem>> unsentOutbox(AppDatabase db) async => [
      for (final o in await db.getAllSyncItems())
        if (o.status != 'synced') o,
    ];
