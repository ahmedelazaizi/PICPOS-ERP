// سطر تحصيل الشيك على SQLite.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reporting_rp4_cheque_cases.dart';

void main() {
  late AppDatabase db;
  reportingRp4ChequeCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
