import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared by host widget checks and the device entrypoint; no platform mocking.
class PhoneDriver {
  PhoneDriver(this.tester, {this.output});
  final WidgetTester tester;
  final Directory? output;
  final results = <Map<String, Object?>>[];
  int _shot = 0;

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder field(String label) => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        (w.decoration?.labelText == label || w.decoration?.hintText == label),
  );

  Future<void> until(
    bool Function() condition,
    String description, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final clock = Stopwatch()..start();
    while (!condition()) {
      if (clock.elapsed >= timeout) {
        throw TimeoutException(
          '$description; visible: ${texts().join(' | ')}',
          timeout,
        );
      }
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> wait(Finder finder) => until(
    () => finder.evaluate().isNotEmpty,
    'Waiting for ${finder.description}',
  );

  Future<void> tap(Finder finder) async {
    await wait(finder);
    expect(
      finder,
      findsOneWidget,
      reason: 'Ambiguous tap: ${finder.description}',
    );
    await tester.ensureVisible(finder);
    await tester.pump();
    await until(() {
      if (finder.hitTestable().evaluate().isEmpty) return false;
      final w = tester.widget(finder);
      return w is ButtonStyleButton ? w.onPressed != null : true;
    }, 'Enabled and hittable ${finder.description}');
    await tester.tap(finder);
    await tester.pump();
  }

  Future<void> text(Finder finder, String value) async {
    await wait(finder);
    await tester.ensureVisible(finder);
    await tester.enterText(finder, value);
    // Input injection is not an IME test. Release focus so the real device
    // keyboard cannot obscure subsequent controls; no clipboard is involved.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    final editable = find.descendant(
      of: finder,
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(editable).controller.text,
      value,
      reason: 'Injected text must survive the field rebuild',
    );
  }

  List<String> texts() => tester
      .widgetList<Text>(find.byType(Text))
      .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
      .toList();

  Future<void> shot(String name) async {
    if (output == null) return;
    await tester.pump();
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) throw StateError('No root OffsetLayer');
    // Same root-layer method as integration_test/support/visual_harness.dart.
    final visible = texts().join('\n');
    final captured = await tester.runAsync(() async {
      final image = await layer.toImage(
        Offset.zero & view.size,
        pixelRatio: tester.view.devicePixelRatio,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('PNG encoding failed');
      output!.createSync(recursive: true);
      final basename = '${(++_shot).toString().padLeft(3, '0')}_$name';
      await File(
        '${output!.path}/$basename.png',
      ).writeAsBytes(data.buffer.asUint8List());
      await File('${output!.path}/$basename.texts.txt').writeAsString(visible);
      return true;
    });
    if (captured != true) {
      throw StateError('Root-layer screenshot failed: $name');
    }
  }

  /// Returns false after recording a failed journey; caller decides dependencies.
  Future<bool> journey(String id, Future<void> Function() body) async {
    final clock = Stopwatch()..start();
    output?.createSync(recursive: true);
    String? error;
    try {
      await body();
      final exception = tester.takeException();
      if (exception != null) throw exception;
      await shot(id);
    } catch (e, stack) {
      error = '$e\n$stack';
      try {
        await shot('${id}_FAIL');
      } catch (capture) {
        error += '\nScreenshot: $capture';
      }
    }
    final row = <String, Object?>{
      'journey': id,
      'status': error == null ? 'PASS' : 'FAIL',
      'milliseconds': clock.elapsedMilliseconds,
      if (error != null) 'error': error,
    };
    results.add(row);
    if (output != null) {
      await File(
        '${output!.path}/results.json',
      ).writeAsString(jsonEncode(results), flush: true);
    }
    // ignore: avoid_print
    print('PHONE_AUTO_RESULT ${jsonEncode(row)}');
    return error == null;
  }
}

/// Runtime config is pushed to the debug app cache *after* build/install.
Future<Map<String, dynamic>> readPhoneConfig() async {
  final file = File('${Directory.systemTemp.path}/phone_auto_config.json');
  final config = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  final uri = Uri.parse(config['url'] as String);
  final van = config['kind'] == 'van';
  if (config['database'] != 'picpos_qa_phoneauto' ||
      uri.scheme != (van ? 'http' : 'https') ||
      uri.host != '127.0.0.1' ||
      uri.port != (van ? 18080 : 18443)) {
    throw StateError('Refusing non-QA host: $uri / ${config['database']}');
  }
  return config;
}
