// D2 على SQLite: السيناريوهات في shift_boundary_scenarios.dart (وتُشغَّل نفسُها على PG المؤقت).
import 'package:picpos_erp/data/database/database.dart';

import 'shift_boundary_scenarios.dart';

void main() => defineShiftBoundaryScenarios(() async => AppDatabase.forTesting());