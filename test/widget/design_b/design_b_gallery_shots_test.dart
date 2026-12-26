@Tags(['golden'])
library;

// معرضُ مكوّنات B: صورةٌ لكلّ نمط تخطيطٍ وعائلة حوارٍ بالوضعين في
// `build/design_b_shots/gallery/` — مرجعُ عمّال الشاشات، لا مقارنةَ بكسل.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_danger_confirm.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_dialog.dart';

import '../../helpers/screenshot_fonts.dart';
import 'design_b_demos.dart';
import 'design_b_rig.dart';

PicPosDialog _voucher(BuildContext c) => PicPosDialog(
  icon: PhosphorIconsBold.arrowCircleDown,
  title: 'سند قبض',
  subtitle: 'RV-0147',
  onCancel: () => Navigator.pop(c),
  secondaryActions: [
    PicPosDialogAction(
      label: 'طباعة A4',
      icon: PhosphorIconsBold.printer,
      onPressed: () {},
    ),
  ],
  primaryAction: PicPosDialogAction(label: 'حفظ السند', onPressed: () {}),
  body: [
    for (final f in ['العميل', 'المبلغ', 'الصندوق'])
      PicPosDialogField(
        label: f,
        required: true,
        child: const Text('مؤسسة الياسمين'),
      ),
    const PicPosDialogSummary(
      rows: [(label: 'الرصيد', value: '120.000', color: null)],
    ),
  ],
);

final _dialogs = <String, void Function(BuildContext)>{
  'dialog_center': (c) => showDialog<void>(context: c, builder: _voucher),
  'dialog_side': (c) => showPicPosSideSheet<void>(c, builder: _voucher),
  'dialog_anchored': (c) => showPicPosAnchoredDialog<void>(c, builder: _voucher),
  'dialog_confirm': (c) => showPicPosConfirm(
    c,
    icon: PhosphorIconsBold.trash,
    title: 'حذف الصنف',
    message: 'سيُحذف الصنف من القوائم، وتبقى حركته السابقة.',
    danger: true,
  ),
  'dialog_danger': (c) => showPicPosDangerConfirm(
    c,
    icon: PhosphorIconsBold.trash,
    title: 'حذف البيانات',
    message: 'لا يمكن التراجع عن هذا الإجراء.',
    actionLabel: 'حذف',
    typedWord: 'حذف',
    willDelete: const ['الفواتير', 'السندات'],
    willRemain: const ['المستخدمون'],
    metaRows: const [(label: 'عدد السجلات', value: '1,204')],
  ),
};

void main() {
  testWidgets('معرض مكوّنات B', skip: designBSkip != null, (tester) async {
    await loadScreenshotFonts();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(1166, 705);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> shoot(String name, bool dark, Widget home) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      );
      await tester.pumpAndSettle();
      if (_dialogs[name] case final open?) {
        open(tester.element(find.text('تصدير')));
        await tester.pumpAndSettle();
      }
      // ignore: invalid_use_of_protected_member
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      await tester.runAsync(() async {
        final image = await layer.toImage(
          Offset.zero & tester.view.physicalSize,
        );
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/design_b_shots/gallery/${name}_${dark ? 'dark' : 'light'}.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    for (final dark in [false, true]) {
      for (final MapEntry(key: name, value: demo) in designBDemos.entries) {
        await shoot(name, dark, demo());
      }
      for (final name in _dialogs.keys) {
        await shoot(name, dark, designBDemos['B1_split']!());
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}