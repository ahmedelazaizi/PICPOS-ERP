import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_body_handle.dart';
import '../../picpos_shell/picpos_dialog.dart';

import '../../../data/providers/providers.dart';
import '../../../services/scale_service.dart';
import '../../../services/cash_drawer_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ── Part files (mixin-based extraction) ─────────────────────────────────
part 'hardware/hardware_scale.dart';

/// Widget for managing hardware devices (Scanner, Printer, Scale)
class HardwareSettingsWidget extends ConsumerStatefulWidget {
  /// جسمٌ بلا زرِّ حفظٍ داخليّ — الزرُّ انتقل إلى تذييل `PicPosDialog`.
  final bool picposChrome;

  /// تسجّل فيه الحالةُ إجراءَ الحفظ ليبلغه زرُّ التذييل.
  final PicPosBodyHandle? saveHandle;

  const HardwareSettingsWidget({
    super.key,
    this.picposChrome = false,
    this.saveHandle,
  });

  @override
  ConsumerState<HardwareSettingsWidget> createState() =>
      _HardwareSettingsWidgetState();
}

class _HardwareSettingsWidgetState extends ConsumerState<HardwareSettingsWidget>
    with _HardwareScaleMixin {
  bool _autoPrint = false;
  bool _scannerSound = true;
  String _receiptCodeType = 'barcode';
  String _receiptFooter = '';

  // Cash drawer
  String? _cashDrawerPrinter;

  // Scale — mixin fields
  @override String? selectedScalePort;
  @override int selectedBaudRate = 9600;
  @override late bool scaleConnected;
  @override late List<String> availablePorts;
  @override final List<int> baudRates = [2400, 4800, 9600, 19200, 38400, 57600, 115200];
  @override String scaleModel = 'auto';
  @override String scaleReadType = 'auto';
  @override int scaleDataBits = 8;
  @override String scaleHandshake = 'none';
  @override String scaleParity = 'none';
  @override String scaleStopBits = 'one';
  @override int scaleWaitTime = 30;
  @override double scaleMinWeight = 0.0;
  @override double scaleWeightAlert = 0.0;
  @override ScaleConnectionType scaleConnectionType = ScaleConnectionType.serial;
  @override String scaleTcpHost = '';
  @override int scaleTcpPort = 4001;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    widget.saveHandle?.register(_saveSettings);
    scaleConnected = ScaleService.instance.isConnected;
    availablePorts = ScaleService.getAvailablePorts();
    _loadSettings();
    _tryScaleAutoConnect();
  }

  Future<void> _tryScaleAutoConnect() async {
    if (!scaleConnected) {
      final connected = await ScaleService.instance.autoConnect();
      if (mounted && connected) setState(() => scaleConnected = true);
    }
  }

  Future<void> _loadSettings() async {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    final autoPrint = await settingsRepo.getSetting('auto_print_receipt');
    final scannerSound = await settingsRepo.getSetting('scanner_sound');
    final receiptFooter = await settingsRepo.getSetting('receipt_footer');
    final codeType = await settingsRepo.getSetting('receipt_code_type');
    final cashDrawer = await settingsRepo.getSetting('cash_drawer_printer');

    final scaleSettings = await ScaleService.instance.getSavedSettings();
    final savedPort = scaleSettings['port'] as String?;
    final savedBaudRate = scaleSettings['baudRate'] as int? ?? 9600;
    final savedConnType = scaleSettings['connectionType'] as String? ?? 'serial';
    final savedTcpHost = scaleSettings['tcpHost'] as String? ?? '';
    final savedTcpPort = scaleSettings['tcpPort'] as int? ?? 4001;

    final prefs = await SharedPreferences.getInstance();
    final scModel = prefs.getString('scale_model') ?? 'auto';
    final scReadType = prefs.getString('scale_read_type') ?? 'auto';
    final scDataBits = prefs.getInt('scale_data_bits') ?? 8;
    final scHandshake = prefs.getString('scale_handshake') ?? 'none';
    final scParity = prefs.getString('scale_parity') ?? 'none';
    final scStopBits = prefs.getString('scale_stop_bits') ?? 'one';
    final scWaitTime = prefs.getInt('scale_wait_time') ?? 30;
    final scMinWeight = prefs.getDouble('scale_min_weight') ?? 0.0;
    final scWeightAlert = prefs.getDouble('scale_weight_alert') ?? 0.0;

    if (mounted) {
      setState(() {
        _autoPrint = autoPrint == 'true';
        _scannerSound = scannerSound != 'false';
        _receiptFooter = receiptFooter ?? '';
        _receiptCodeType = codeType ?? 'barcode';
        _cashDrawerPrinter = cashDrawer;
        if (savedPort != null && availablePorts.contains(savedPort)) selectedScalePort = savedPort;
        selectedBaudRate = savedBaudRate;
        scaleConnectionType = savedConnType == 'tcp' ? ScaleConnectionType.tcp : ScaleConnectionType.serial;
        scaleTcpHost = savedTcpHost;
        scaleTcpPort = savedTcpPort;
        scaleModel = scModel;
        scaleReadType = scReadType;
        scaleDataBits = scDataBits;
        scaleHandshake = scHandshake;
        scaleParity = scParity;
        scaleStopBits = scStopBits;
        scaleWaitTime = scWaitTime;
        scaleMinWeight = scMinWeight;
        scaleWeightAlert = scWeightAlert;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    final sections = SingleChildScrollView(
      child: Column(children: [
        _buildScannerSection(), const SizedBox(height: 16),
        _buildPrinterSection(), const SizedBox(height: 16),
        _buildCashDrawerSection(), const SizedBox(height: 16),
        buildScaleSection(), const SizedBox(height: 16),
      ]),
    );

    // في غلاف PicPos: لا زرَّ حفظٍ هنا ولا `Directionality` — الغلافُ يوفّر
    // الاثنين، وزرٌّ ثانٍ في الجسم يجعل للحوار زرَّي حفظٍ لا يُعرف أيُّهما.
    if (widget.picposChrome) return sections;

    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Column(
        children: [
          Expanded(child: sections),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity, height: 48,
            child: ElevatedButton(onPressed: _saveSettings, child:  Text(tr('حفظ الإعدادات'))),
          ),
        ],
      ),
    );
  }

  // ── Scanner Section ────────────────────────────────────────────────

  Widget _buildScannerSection() {
    return buildSectionCard(
      title: tr('ماسح الباركود'), icon: PhosphorIconsBold.barcode, iconColor: AppColors.primary,
      children: [
        SwitchListTile(title:  Text(tr('صوت عند المسح')), subtitle:  Text(tr('تشغيل صوت عند مسح باركود بنجاح')), value: _scannerSound, onChanged: (v) => setState(() => _scannerSound = v), contentPadding: EdgeInsets.zero),
        const Divider(),
         Text(tr('ملاحظة: ماسح الباركود USB يعمل تلقائياً'), style: TextStyle(color: context.picposMuted, fontSize: FontScale.caption)),
      ],
    );
  }

  // ── Printer Section ────────────────────────────────────────────────

  Widget _buildPrinterSection() {
    return buildSectionCard(
      title: tr('الطابعة الحرارية'), icon: PhosphorIconsBold.printer, iconColor: AppColors.warning,
      children: [
        SwitchListTile(title:  Text(tr('طباعة تلقائية')), subtitle:  Text(tr('طباعة الفاتورة تلقائياً بعد كل عملية بيع')), value: _autoPrint, onChanged: (v) => setState(() => _autoPrint = v), contentPadding: EdgeInsets.zero),
        const Divider(),
        TextField(
          decoration:  InputDecoration(labelText: tr('نص ذيل الفاتورة'), hintText: tr('شكراً لزيارتكم')),
          controller: TextEditingController(text: _receiptFooter)..selection = TextSelection.fromPosition(TextPosition(offset: _receiptFooter.length)),
          onChanged: (v) => _receiptFooter = v, maxLines: 2,
        ),
        const Divider(),
        DropdownButtonFormField<String>(
          initialValue: _receiptCodeType,
          decoration:  InputDecoration(labelText: tr('نوع الكود على الإيصال'), prefixIcon: const Icon(PhosphorIconsBold.qrCode)),
          items:  [
            DropdownMenuItem(value: 'barcode', child: Text(tr('باركود'))),
            DropdownMenuItem(value: 'qr_code', child: Text(tr('QR كود'))),
            DropdownMenuItem(value: 'none', child: Text(tr('بدون'))),
          ],
          onChanged: (v) => setState(() => _receiptCodeType = v ?? 'barcode'),
        ),
      ],
    );
  }

  // ── Cash Drawer Section ────────────────────────────────────────────

  Widget _buildCashDrawerSection() {
    return buildSectionCard(
      title: tr('درج النقد'), icon: PhosphorIconsBold.wallet, iconColor: AppColors.warning,
      children: [
         Text(tr('درج النقد يتصل بالطابعة الحرارية عبر كابل RJ12. حدد الطابعة لإرسال أمر الفتح.'), style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted)),
        const SizedBox(height: 12),
        TextField(
          decoration:  InputDecoration(labelText: tr('اسم الطابعة (للدرج)'), hintText: tr('مثال: POS58 أو XP-58'), prefixIcon: const Icon(PhosphorIconsBold.printer)),
          controller: TextEditingController(text: _cashDrawerPrinter ?? '')..selection = TextSelection.collapsed(offset: _cashDrawerPrinter?.length ?? 0),
          onChanged: (v) => _cashDrawerPrinter = v.isEmpty ? null : v,
        ),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: ElevatedButton.icon(
          onPressed: _testCashDrawer, icon: const Icon(PhosphorIconsBold.wallet, size: IconScale.small), label:  Text(tr('اختبار فتح الدرج')),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
        )),
      ],
    );
  }

  Future<void> _testCashDrawer() async {
    if (mounted) {
      final cashDrawer = CashDrawerService();
      final success = await cashDrawer.openDrawer(printerName: _cashDrawerPrinter);
      if (mounted) showCashDrawerTestResult(context, success);
    }
  }


  // ── Helper: Section Card ──────────────────────────────────────────

  @override
  Widget buildSectionCard({required String title, required IconData icon, required Color iconColor, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: context.picposField, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [Icon(icon, color: iconColor, size: IconScale.medium), const SizedBox(width: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.bold))]),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget buildStatusBadge(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: IconScale.compact), const SizedBox(width: 4),
        Text(text, style: TextStyle(color: color, fontSize: FontScale.caption, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  // ── Save Settings ─────────────────────────────────────────────────

  Future<void> _saveSettings() async {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    await settingsRepo.saveSetting('auto_print_receipt', _autoPrint.toString());
    await settingsRepo.saveSetting('scanner_sound', _scannerSound.toString());
    await settingsRepo.saveSetting('receipt_footer', _receiptFooter);
    await settingsRepo.saveSetting('receipt_code_type', _receiptCodeType);
    if (_cashDrawerPrinter != null) await settingsRepo.saveSetting('cash_drawer_printer', _cashDrawerPrinter!);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scale_model', scaleModel);
    await prefs.setString('scale_read_type', scaleReadType);
    await prefs.setInt('scale_data_bits', scaleDataBits);
    await prefs.setString('scale_handshake', scaleHandshake);
    await prefs.setString('scale_parity', scaleParity);
    await prefs.setString('scale_stop_bits', scaleStopBits);
    await prefs.setInt('scale_wait_time', scaleWaitTime);
    await prefs.setDouble('scale_min_weight', scaleMinWeight);
    await prefs.setDouble('scale_weight_alert', scaleWeightAlert);

    ref.invalidate(receiptCodeTypeProvider);

    if (mounted) AppToast.show(context, tr('تم حفظ الإعدادات بنجاح'), type: ToastType.success);
  }
}

/// Show the drawer-test result using the matching semantic toast type.
void showCashDrawerTestResult(BuildContext context, bool success) {
  AppToast.show(
    context,
    success
        ? tr('تم فتح الدرج بنجاح')
        : tr('فشل فتح الدرج - تأكد من اسم الطابعة'),
    type: success ? ToastType.success : ToastType.error,
  );
}

/// Helper method to show hardware settings in a dialog
///
/// [picpos] `true` ⇒ غلافُ `PicPosDialog`: رأسٌ بأيقونةٍ وعنوانٍ ووصف، وزرُّ
/// الحفظ في التذييل بدل زرٍّ داخلَ الجسم. الافتراضُ `false` فحوارُ UralCash
/// لا يتبدّل فيه بايت.
///
/// ⚠️ **والأقسامُ الأربعةُ تبقى كما هي**: `buildSectionCard` يرسم بطاقةً
/// معنونةً بأرضيّةِ `picposField` — أي أنّها على الهويّة أصلاً منذ جلسةِ
/// الوضع الغامق. الناقصُ كان الغلافَ وحدَه، فلا يُعاد رسمُ ما هو مرسوم.
Future<void> showHardwareSettingsDialog(BuildContext context,
    {bool picpos = false}) {
  if (picpos) {
    final handle = PicPosBodyHandle();
    return showDialog(
      context: context,
      builder: (_) => ValueListenableBuilder<bool>(
        valueListenable: handle.isReady,
        builder: (_, ready, _) => PicPosDialog(
          icon: PhosphorIconsBold.printer,
          accent: AppColors.info,
          title: tr('إعدادات الأجهزة'),
          subtitle: tr('الماسح والطابعة الحرارية ودرج النقد والميزان'),
          width: 660,
          primaryAction: PicPosDialogAction(
            label: tr('حفظ الإعدادات'),
            icon: PhosphorIconsBold.check,
            onPressed: ready ? handle.invoke : null,
          ),
          body: [
            SizedBox(
              height: 560,
              child: HardwareSettingsWidget(
                picposChrome: true,
                saveHandle: handle,
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(handle.dispose);
  }
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title:  Row(children: [
        const Icon(PhosphorIconsBold.printer, color: AppColors.info),
        const SizedBox(width: 8),
        Text(tr('إعدادات الأجهزة')),
      ]),
      content: const SizedBox(width: 500, height: 600, child: HardwareSettingsWidget()),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child:  Text(tr('إلغاء')))],
    ),
  );
}
