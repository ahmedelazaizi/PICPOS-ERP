@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// السيناريوهاتُ نفسُها على PostgreSQL. المخطّطُ يُبنى مرّةً واحدةً للملفّ (دقيقتان)،
// وكلُّ اختبارٍ ينشئ مستخدمَه وأطرافَه وأصنافَه.
import 'package:flutter_test/flutter_test.dart';

import '../../integration_pg/_support/pg_fixture.dart';
import 'support/edit_scenarios.dart';

void main() {
  late PgTestFixture fixture;
  setUpAll(() async => fixture = await bootPgTestSchema());
  tearDownAll(() => fixture.tearDown());
  editScenarios(() async => fixture.db);
}
