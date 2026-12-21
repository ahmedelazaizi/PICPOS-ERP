import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/domain/models/screen_tabs.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_screen_scaffold.dart';
import 'package:picpos_erp/presentation/shell/child_screen_navigation_scope.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/presentation/widgets/notifications/providers/notification_provider.dart';

void main() {
  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unreadNotificationsCountProvider.overrideWith(
            (ref) => Stream.value(0),
          ),
        ],
        child: const MaterialApp(home: _TabHost()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('فتح فرعية يستبدل القائمة ولا يرسمها خلفها', (tester) async {
    await pumpHost(tester);

    await tester.tap(find.text('فتح فرعية'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('child-content')), findsOneWidget);
    expect(find.byKey(const Key('parent-content')), findsNothing);
  });

  testWidgets('رجوع يعيد القائمة ويزيل الفرعية', (tester) async {
    await pumpHost(tester);
    await tester.tap(find.text('فتح فرعية'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('picpos_header_back')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('parent-content')), findsOneWidget);
    expect(find.byKey(const Key('child-content')), findsNothing);
  });

  testWidgets('فتح المفتوحة ينشّطها دون تكرار', (tester) async {
    await pumpHost(tester);
    await tester.tap(find.text('فتح فرعية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فتح فرعية'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('child-content')), findsOneWidget);
    expect(find.text('96'), findsOneWidget);
  });

  testWidgets('زر X للفرعية يعيد الأب بلا تبويب متروك', (tester) async {
    await pumpHost(tester);
    await tester.tap(find.text('فتح فرعية'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(PhosphorIconsBold.x));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('parent-content')), findsOneWidget);
    expect(find.byKey(const Key('child-content')), findsNothing);
    expect(find.text('17'), findsOneWidget);
  });
}

class _TabHost extends StatefulWidget {
  const _TabHost();

  @override
  State<_TabHost> createState() => _TabHostState();
}

class _TabHostState extends State<_TabHost> {
  ScreenTabs _tabs = ScreenTabs.of(17);

  void _openChild() => setState(() => _tabs = _tabs.openChild(17, 96));

  @override
  Widget build(BuildContext context) {
    final active = _tabs.active;
    final isChild = active == 96;
    final screen = isChild
        ? PicPosScreenScaffold(
            title: 'تفصيل',
            body: const Text('تفصيل', key: Key('child-content')),
          )
        : Scaffold(
            body: const Center(
              child: Text('قائمة الأب', key: Key('parent-content')),
            ),
          );
    return Scaffold(
      body: Column(
        children: [
          ScreenTabsBar(
            tabs: [
              for (final index in _tabs.order)
                ScreenTabView(
                  index: index,
                  label: index == 17
                      ? 'القائمة'
                      : index == 96
                      ? 'التفصيل'
                      : 'تبويب آخر',
                  icon: PhosphorIconsBold.fileText,
                  closable:
                      _tabs.order.length > 1 || _tabs.parentOf(index) != null,
                ),
            ],
            active: active,
            onSelect: (index) => setState(() => _tabs = _tabs.open(index)),
            onClose: (index) => setState(() => _tabs = _tabs.close(index)),
          ),
          Text(_tabs.order.join(',')),
          ElevatedButton(onPressed: _openChild, child: const Text('فتح فرعية')),
          Expanded(
            child: ChildScreenNavigationScope(
              onBack: _tabs.parentOf(active) == null
                  ? null
                  : () => setState(() => _tabs = _tabs.returnFromChild(active)),
              child: screen,
            ),
          ),
        ],
      ),
    );
  }
}
