// D1 على SQLite: السيناريوهات في `order_number_scenarios.dart` (وتُشغَّل نفسُها على PG المؤقت).
import 'package:picpos_erp/data/database/database.dart';

import 'order_number_scenarios.dart';

void main() => defineOrderNumberScenarios(() async => AppDatabase.forTesting());
