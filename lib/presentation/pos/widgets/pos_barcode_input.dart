import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/logging/diagnostic_logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_osk.dart';
import '../../../data/database/database.dart';
import '../../../data/providers/barcode_index_provider.dart';
import '../providers/pos_controller.dart';
import '../../picpos_shell/picpos_surface.dart';

/// Barcode input for POS — handles USB/Bluetooth barcode scanners.
///
/// Terminators accept manual entry; only a timed hardware burst can submit
/// on an idle gap. Lookup is serialized without blocking key capture.
class PosBarcodeInput extends ConsumerStatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final Function(String) onSubmitted;

  /// الحشوُ الرأسيُّ داخلَ الحقل — المتحكّمُ الأكبرُ في ارتفاعه.
  ///
  /// الافتراضيُّ ١٦ هو القيمةُ القائمةُ حرفاً بحرف، فلا يتغيّر شيءٌ لمن لا
  /// يمرّره. و`PosLayoutPolicy` تنزل به في PicPos وحدَه بعد بلاغ المالك
  /// «تقليل ارتفاع خانتى البحث قليلاً».
  final double contentPaddingV;

  /// الحشوُ الرأسيُّ للشريط الحاوي.
  final double rowPaddingV;

  /// نصٌّ مكتوبٌ يصل كما هو بمسافاته (اسمُ صنف)؛ وغيرُه رمزٌ تُحذف مسافاتُه.
  /// `null` ⇒ كلُّ نصٍّ رمز.
  final bool Function(String)? isName;

  const PosBarcodeInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.contentPaddingV = 16,
    this.rowPaddingV = 12,
    this.isName,
  });

  @override
  ConsumerState<PosBarcodeInput> createState() => _PosBarcodeInputState();
}

class _PosBarcodeInputState extends ConsumerState<PosBarcodeInput> {
  final _scanQueue = SerialScanQueue();
  final _burst = BarcodeBurstAssembler();
  Timer? _idleTimer;
  bool _hasText = false;
  bool _burstStartedOutsideScanner = false;

  // Some scanners emit their "end of scan" terminator as a CHARACTER (CR/LF/
  // Tab) that lands in the field instead of triggering onSubmitted. Detect it
  // in onChanged and submit (Spec 136 ISS-6).
  static final RegExp _terminator = RegExp(r'[\r\n\t]');

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    widget.controller.addListener(_onControllerChanged);
    HardwareKeyboard.instance.addHandler(_captureScannerKey);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    HardwareKeyboard.instance.removeHandler(_captureScannerKey);
    _idleTimer?.cancel();
    super.dispose();
  }

  void _onControllerChanged() {
    final hasText = widget.controller.text.isNotEmpty;
    if (mounted && hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
  }

  bool get _canCapture {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    final primary = FocusManager.instance.primaryFocus;
    return widget.focusNode.hasFocus ||
        primary?.context == null ||
        (primary!.context!.widget is! EditableText &&
            primary.context!.findAncestorWidgetOfExactType<EditableText>() ==
                null);
  }

  bool _captureScannerKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!_canCapture) {
      _burst.reset();
      _idleTimer?.cancel();
      return false;
    }
    final character = _scannerCharacter(event);
    if (character == null || character.isEmpty) return false;
    if (character == '\n' &&
        widget.focusNode.hasFocus &&
        !_burstStartedOutsideScanner &&
        widget.controller.text.isNotEmpty) {
      _submitBarcode(widget.controller.text);
      return true;
    }
    if (!_burst.hasPendingCharacters && character != '\n') {
      _burstStartedOutsideScanner = !widget.focusNode.hasFocus;
    }
    for (final barcode in _burst.feed(character, event.timeStamp)) {
      _submitCapturedBarcode(barcode);
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(
      _burst.idleGap,
      () => _flushIdleBurst(event.timeStamp + _burst.idleGap),
    );
    return !widget.focusNode.hasFocus;
  }

  String? _scannerCharacter(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return null;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.tab)
      return '\n';
    return event.character;
  }

  void _flushIdleBurst(Duration timestamp) {
    if (!_canCapture) {
      _burst.reset();
      return;
    }
    for (final barcode in _burst.flush(timestamp)) {
      if (_burstStartedOutsideScanner ||
          normalizeScannedBarcode(widget.controller.text) == barcode) {
        _submitCapturedBarcode(barcode);
      }
    }
  }

  void _submitCapturedBarcode(String barcode) {
    final current = normalizeScannedBarcode(widget.controller.text);
    if (current.startsWith(barcode)) {
      final remainder = current.substring(barcode.length);
      widget.controller.value = TextEditingValue(
        text: remainder,
        selection: TextSelection.collapsed(offset: remainder.length),
      );
    } else if (_burstStartedOutsideScanner && !_burst.hasPendingCharacters) {
      widget.controller.clear();
    }
    _queueBarcode(barcode);
  }

  // Embedded suffixes can carry several scans in one platform text update.
  void _onChanged(String val) {
    if (!_terminator.hasMatch(val)) return;
    final segments = val.split(_terminator);
    for (final barcode in segments.take(segments.length - 1)) {
      _submitBarcode(barcode);
    }
    final remainder = segments.last;
    widget.controller.value = TextEditingValue(
      text: remainder,
      selection: TextSelection.collapsed(offset: remainder.length),
    );
  }

  void _clearField() {
    _idleTimer?.cancel();
    _burst.reset();
    _burstStartedOutsideScanner = false;
    widget.controller.clear();
  }

  /// Submit the barcode — on Enter or an embedded terminator character.
  void _submitBarcode(String barcode) {
    _clearField();
    _queueBarcode(barcode);
  }

  // Async lookup completion must never clear a newer scanner prefix.
  void _queueBarcode(String barcode) {
    final text = widget.isName?.call(barcode) ?? false
        ? barcode.trim()
        : normalizeScannedBarcode(barcode);
    if (text.isEmpty) return;

    unawaited(
      DiagnosticLogger.log(
        'BARCODE-INPUT',
        'submit len=${text.length}',
      ).catchError((_) {}),
    );
    debugPrint('[BarcodeInput] Submit: "$text" (${text.length} chars)');

    unawaited(
      _scanQueue.submit(() async {
        if (mounted) await widget.onSubmitted(text);
      }),
    );
  }

  /// Show the custom on-screen keyboard
  void _showTouchKeyboard(BuildContext context) {
    AppOSK.show(
      context,
      controller: widget.controller,
      isNumeric: false,
      onSubmitted: () => _submitBarcode(widget.controller.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep the live cache subscribed while this scanner is mounted, without
    // rebuilding the input for each catalog/stock change.
    ref.watch(productBarcodeIndexProvider.select((snapshot) => snapshot != null));
    final isSupermarket = ref.watch(
      posControllerProvider.select(
        (state) => state.industryMode == IndustryMode.supermarket,
      ),
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: widget.rowPaddingV,
      ),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border(
          bottom: BorderSide(
            color: context.picposHairline.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.tab &&
                      widget.focusNode.hasFocus) {
                    _submitBarcode(widget.controller.text);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: FontScale.title,
                  ),
                  decoration: InputDecoration(
                    hintText: isSupermarket
                        ? tr('امسح الباركود الآن...')
                        : tr('امسح الباركود أو اكتب الرقم واضغط Enter...'),
                    prefixIcon: const Icon(
                      PhosphorIconsBold.barcode,
                      color: AppColors.primary,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.controller.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(PhosphorIconsBold.xCircle),
                            onPressed: () {
                              widget.controller.clear();
                              _idleTimer?.cancel();
                              _burst.reset();
                            },
                          ),
                        // Keyboard icon for touch manual trigger
                        IconButton(
                          icon: const Icon(PhosphorIconsBold.keyboard),
                          onPressed: () => _showTouchKeyboard(context),
                        ),
                        if (widget.controller.text.isEmpty)
                          _buildScannerPulse(),
                      ],
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: context.picposField,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: widget.contentPaddingV,
                    ),
                  ),
                  // Primary path: fire on Enter — when the scanner finishes
                  // sending the barcode, or the user types and presses Enter.
                  onSubmitted: (val) {
                    // Ignore a late platform submit for text already consumed
                    // by a hardware or embedded-terminator event.
                    if (val.isNotEmpty && val == widget.controller.text) {
                      _submitBarcode(val);
                    }
                  },
                  // Spec 136 ISS-6: platform text updates may embed CR/LF/Tab.
                  onChanged: _onChanged,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScannerPulse() {
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Tooltip(
        message: tr('الماسح الضوئي نشط — امسح الباركود أو اكتب واضغط Enter'),
        child: const Icon(
          PhosphorIconsBold.scan,
          color: AppColors.success,
          size: IconScale.medium,
        ),
      ),
    );
  }
}
