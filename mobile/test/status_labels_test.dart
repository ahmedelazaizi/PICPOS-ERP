// CON-AD guard: every state a screen prints by `.name` has a translation, in
// both languages (a missing key would show the English identifier raw).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/data/local_store.dart' show OutboxStatus;
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/state/app_controller.dart' show VisitState;

void main() {
  final names = <String, List<String>>{
    'OutboxStatus': [for (final v in OutboxStatus.values) v.name],
    'VisitState': [for (final v in VisitState.values) v.name],
  };

  for (final locale in ['ar', 'en']) {
    names.forEach((enumName, values) {
      for (final name in values) {
        test('[$locale] $enumName.$name has a translation', () {
          final shown = S(Locale(locale)).t(name);
          expect(shown, isNot(name), reason: 'add "$name" to the string table');
          expect(shown.trim(), isNotEmpty);
        });
      }
    });
  }
}
