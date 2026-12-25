// حفظُ تعديلِ فاتورةٍ بلا تغييرٍ لا يضيف قيداً ولا حركة — SQLite.
import 'package:picpos_erp/data/database/database.dart';

import 'support/edit_scenarios.dart';

void main() => editScenarios(() async => AppDatabase.forTesting());
