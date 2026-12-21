// WIZ-1 (T1) — مكوّناتُ الإعداد الأول: حقلٌ بـ`errorText`، وبطاقةٌ بسطر `meta`
// ومؤشّر تحقّق، وcallout بأربع نغماتٍ بلا شريطٍ جانبيّ؛ مع إثبات أنّ الاستعمالَ
// القديمَ (المعاملاتُ القديمةُ وحدَها) لم يتغيّر.
import 'dart:ui' show SemanticsFlag, SemanticsValidationResult;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_callout.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_choice_card.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_field.dart';

Widget _host(
  Widget child, {
  TextDirection dir = TextDirection.rtl,
  Brightness brightness = Brightness.light,
}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Directionality(
        textDirection: dir,
        child: Scaffold(body: Center(child: SizedBox(width: 420, child: child))),
      ),
    );

OutlineInputBorder _border(WidgetTester t, {bool focused = false}) {
  final d = t.widget<TextField>(find.byType(TextField)).decoration!;
  return (focused ? d.focusedBorder : d.enabledBorder)! as OutlineInputBorder;
}

BoxDecoration _calloutBox(WidgetTester t) {
  final c = t.widget<Container>(
    find
        .descendant(
          of: find.byType(FirstRunCallout),
          matching: find.byType(Container),
        )
        .first,
  );
  return c.decoration! as BoxDecoration;
}

void main() {
  group('FirstRunField', () {
    testWidgets('بلا errorText: المظهرُ القديم (حدّ 1 رفيع، لا أيقونة ولا رسالة)',
        (t) async {
      await t.pumpWidget(_host(
        const FirstRunField(label: 'الاسم', value: 'س', hint: 'ملمح'),
      ));
      final b = _border(t);
      expect(b.borderSide.width, 1);
      expect(b.borderSide.color, PicPosTheme.lightHairline);
      expect(b.borderRadius, BorderRadius.circular(9));
      // لا تجاوزَ لحدّ التركيز: يبقى لثيم المنصّة.
      expect(t.widget<TextField>(find.byType(TextField)).decoration!.focusedBorder, isNull);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('errorText فارغ يعامَل كغيابه', (t) async {
      await t.pumpWidget(_host(
        const FirstRunField(label: 'الاسم', value: '', errorText: ''),
      ));
      expect(_border(t).borderSide.width, 1);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('errorText: حدّ أحمر 1.5 ورسالةٌ تحت الحقل', (t) async {
      await t.pumpWidget(_host(
        const FirstRunField(label: 'الاسم', value: '', errorText: 'الاسم مطلوب'),
      ));
      final b = _border(t);
      expect(b.borderSide.width, 1.5);
      expect(b.borderSide.color, AppColors.error);
      expect(_border(t, focused: true).borderSide.width, 2);
      expect(find.text('الاسم مطلوب'), findsOneWidget);
      // الرسالةُ تحت الحقل لا فوقه.
      expect(
        t.getTopLeft(find.text('الاسم مطلوب')).dy,
        greaterThan(t.getBottomLeft(find.byType(TextField)).dy - 1),
      );
      final msg = t.widget<Text>(find.text('الاسم مطلوب'));
      expect(msg.style!.color, AppColors.errorDark);
    });

    testWidgets('دلالةٌ للقارئ الشاشيّ: الحقلُ غيرُ صالحٍ والرسالةُ حيّة', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(_host(
        const FirstRunField(label: 'الاسم', value: '', errorText: 'الاسم مطلوب'),
      ));
      expect(
        t.getSemantics(find.byType(TextField)).getSemanticsData().validationResult,
        SemanticsValidationResult.invalid,
      );
      expect(
        find.bySemanticsLabel('الاسم مطلوب'),
        findsOneWidget,
      );
      h.dispose();
    });

    testWidgets('ظهور الخطأ وزواله لا يُفقد النصَّ ولا التركيز', (t) async {
      Widget build(String? err) => _host(
            FirstRunField(label: 'الاسم', value: 'abc', errorText: err),
          );
      await t.pumpWidget(build(null));
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.pumpWidget(build('خطأ'));
      expect(find.text('abc'), findsOneWidget);
      expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
          isTrue);
      await t.pumpWidget(build(null));
      expect(find.text('abc'), findsOneWidget);
      expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
          isTrue);
    });

    testWidgets('لا يُدخل مفتاحَ first_run_error (الخاصّ بالتذييل)', (t) async {
      await t.pumpWidget(_host(
        const FirstRunField(label: 'ل', value: '', errorText: 'خطأ'),
      ));
      expect(find.byKey(const ValueKey('first_run_error')), findsNothing);
    });

    testWidgets('RTL: أيقونةُ الخطأ على يمين نصّها، وLTR على يساره', (t) async {
      const f = FirstRunField(label: 'ل', value: '', errorText: 'خطأ');
      await t.pumpWidget(_host(f));
      expect(t.getCenter(find.byIcon(Icons.error_outline)).dx,
          greaterThan(t.getCenter(find.text('خطأ')).dx));
      await t.pumpWidget(_host(f, dir: TextDirection.ltr));
      expect(t.getCenter(find.byIcon(Icons.error_outline)).dx,
          lessThan(t.getCenter(find.text('خطأ')).dx));
    });

    testWidgets('كلُّ المعاملات القديمة تعمل: readOnly/obscure/ltr/maxLength/suffix',
        (t) async {
      var got = '';
      await t.pumpWidget(_host(
        FirstRunField(
          label: 'ل',
          value: 'v',
          obscure: true,
          ltr: true,
          maxLength: 3,
          suffix: const Icon(Icons.visibility),
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          onChanged: (v) => got = v,
        ),
      ));
      final tf = t.widget<TextField>(find.byType(TextField));
      expect(tf.obscureText, isTrue);
      expect(tf.textDirection, TextDirection.ltr);
      expect(tf.maxLength, 3);
      expect(find.byIcon(Icons.visibility), findsOneWidget);
      await t.enterText(find.byType(TextField), 'x');
      expect(got, 'x');
    });
  });

  group('FirstRunChoiceCard', () {
    FirstRunChoiceCard card({
      bool selected = false,
      String? meta,
      bool check = false,
      VoidCallback? onTap,
    }) =>
        FirstRunChoiceCard(
          icon: Icons.store,
          title: 'مستقل',
          subtitle: 'جهاز واحد',
          selected: selected,
          onTap: onTap ?? () {},
          meta: meta,
          checkIndicator: check,
        );

    ShapeBorder? shape(WidgetTester t) => t
        .widget<Material>(find
            .descendant(
                of: find.byType(FirstRunChoiceCard), matching: find.byType(Material))
            .first)
        .shape;

    testWidgets('الاستعمال القديم: راديو وحدٌّ 1/1.6 وبلا سطر إضافي', (t) async {
      await t.pumpWidget(_host(card()));
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      expect((shape(t)! as RoundedRectangleBorder).side.width, 1);
      expect(find.byIcon(Icons.check), findsNothing);
      await t.pumpWidget(_host(card(selected: true)));
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      expect((shape(t)! as RoundedRectangleBorder).side.width, 1.6);
    });

    testWidgets('onTap يعمل ويُعطَّل بـenabled=false', (t) async {
      var n = 0;
      await t.pumpWidget(_host(card(onTap: () => n++)));
      await t.tap(find.text('مستقل'));
      expect(n, 1);
      await t.pumpWidget(_host(FirstRunChoiceCard(
        icon: Icons.store,
        title: 'مستقل',
        subtitle: 's',
        selected: false,
        enabled: false,
        onTap: () => n++,
      )));
      await t.tap(find.text('مستقل'), warnIfMissed: false);
      expect(n, 1);
    });

    testWidgets('سطر meta يظهر تحت الوصف', (t) async {
      await t.pumpWidget(_host(card(meta: 'محل أو مطعم بجهاز واحد')));
      expect(find.text('محل أو مطعم بجهاز واحد'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('محل أو مطعم بجهاز واحد')).dy,
        greaterThan(t.getBottomLeft(find.text('جهاز واحد')).dy - 1),
      );
    });

    testWidgets('meta فارغ لا يضيف سطراً', (t) async {
      await t.pumpWidget(_host(card()));
      final h1 = t.getSize(find.byType(FirstRunChoiceCard)).height;
      await t.pumpWidget(_host(card(meta: '')));
      expect(t.getSize(find.byType(FirstRunChoiceCard)).height, h1);
    });

    testWidgets('checkIndicator: ✓ للمحدَّد وحلقةٌ فارغةٌ لغيره', (t) async {
      await t.pumpWidget(_host(card(selected: true, check: true)));
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect((shape(t)! as RoundedRectangleBorder).side.width, 1.5);
      await t.pumpWidget(_host(card(check: true)));
      expect(find.byIcon(Icons.check), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
    });

    testWidgets('دلالة: selected وhint=meta', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(_host(card(selected: true, meta: 'تلميح')));
      final d = t.getSemantics(find.byType(FirstRunChoiceCard)).getSemanticsData();
      expect(d.hasFlag(SemanticsFlag.isSelected), isTrue);
      expect(d.hint, contains('تلميح'));
      h.dispose();
    });

    testWidgets('RTL: الأيقونة يمين والمؤشّر يسار، وLTR بالعكس', (t) async {
      final c = card(selected: true, check: true);
      await t.pumpWidget(_host(c));
      expect(t.getCenter(find.byIcon(Icons.store)).dx,
          greaterThan(t.getCenter(find.byIcon(Icons.check)).dx));
      await t.pumpWidget(_host(c, dir: TextDirection.ltr));
      expect(t.getCenter(find.byIcon(Icons.store)).dx,
          lessThan(t.getCenter(find.byIcon(Icons.check)).dx));
    });
  });

  group('FirstRunCallout', () {
    const expectations = {
      FirstRunTone.info: (Icons.info_outline, AppColors.primary),
      FirstRunTone.warning: (Icons.warning_amber_rounded, AppColors.warning),
      FirstRunTone.success: (Icons.check_circle_outline, AppColors.success),
      FirstRunTone.danger: (Icons.error_outline, AppColors.error),
    };

    for (final e in expectations.entries) {
      testWidgets('نغمة ${e.key.name}: أيقونتها ولونها وحدٌّ موحَّد بلا شريط',
          (t) async {
        await t.pumpWidget(_host(
          FirstRunCallout(title: 'عنوان', body: 'نصّ', tone: e.key),
        ));
        expect(find.byIcon(e.value.$1), findsOneWidget);
        final box = _calloutBox(t);
        final border = box.border! as Border;
        // بلا شريطٍ جانبيّ: الأضلاع الأربعة متطابقة وبسماكة 1.
        expect(border.isUniform, isTrue);
        expect(border.top.width, 1);
        expect(box.color!.toARGB32() & 0x00FFFFFF,
            e.value.$2.toARGB32() & 0x00FFFFFF);
        expect(box.color!.a, lessThan(0.15));
        expect(find.text('عنوان'), findsOneWidget);
        expect(find.text('نصّ'), findsOneWidget);
      });
    }

    testWidgets('icon المُمرَّر يغلب أيقونة النغمة', (t) async {
      await t.pumpWidget(_host(const FirstRunCallout(
        title: 'ع',
        tone: FirstRunTone.danger,
        icon: Icons.lock,
      )));
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('بلا body: لا نصّ ثانٍ، ويعمل في الداكن', (t) async {
      await t.pumpWidget(_host(
        const FirstRunCallout(title: 'ع', tone: FirstRunTone.warning),
        brightness: Brightness.dark,
      ));
      expect(find.byType(Text), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('RTL: الأيقونة على يمين العنوان وLTR على يساره', (t) async {
      const c = FirstRunCallout(title: 'عنوان');
      await t.pumpWidget(_host(c));
      expect(t.getCenter(find.byIcon(Icons.info_outline)).dx,
          greaterThan(t.getCenter(find.text('عنوان')).dx));
      await t.pumpWidget(_host(c, dir: TextDirection.ltr));
      expect(t.getCenter(find.byIcon(Icons.info_outline)).dx,
          lessThan(t.getCenter(find.text('عنوان')).dx));
    });

    testWidgets('firstRunToneColor وFirstRunStatusBadge لم يتغيّرا', (t) async {
      expect(firstRunToneColor(FirstRunTone.info), AppColors.primary);
      expect(firstRunToneColor(FirstRunTone.warning), AppColors.warning);
      expect(firstRunToneColor(FirstRunTone.danger), AppColors.error);
      expect(firstRunToneColor(FirstRunTone.success), AppColors.success);
      await t.pumpWidget(_host(const FirstRunStatusBadge(label: 'جاهز')));
      expect(find.text('جاهز'), findsOneWidget);
    });
  });
}
