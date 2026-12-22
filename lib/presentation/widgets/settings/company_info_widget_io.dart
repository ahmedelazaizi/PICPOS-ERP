import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:file_picker/file_picker.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_body_handle.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_panel_groups.dart';
import '../../settings_picpos/widgets/settings_blocks.dart';

import '../../../core/design_system/typography.dart';
import '../../../data/providers/providers.dart';

/// Dialog/Widget for company information and branding
class CompanyInfoWidget extends ConsumerStatefulWidget {
  /// شكلُ لوحة `PANELS.company` — مجموعاتٌ بعناوين بدل قائمةِ حقولٍ عارية.
  ///
  /// ⚠️ **والحقولُ الثلاثةُ الإضافيّةُ ليست تجميلاً**: البريدُ والهاتفُ
  /// الثاني ومفاتيحُ «ما يظهر في الفاتورة» **أعمدةٌ قائمةٌ** في
  /// `CompanySettings` يدعمها `saveReceiptSettings` منذ اليوم، وكانت
  /// تُحفَظ من مكانٍ آخر ولا تُعرَض هنا. فهي كشفُ ما هو موجود لا بناءُ جديد.
  final bool picposChrome;

  /// تسجّل فيه الحالةُ إجراءَ الحفظ ليبلغه زرُّ تذييل `PicPosDialog` — الزرُّ
  /// خرج من الجسم إلى التذييل، والمنطقُ بقي مكانَه.
  final PicPosBodyHandle? saveHandle;

  const CompanyInfoWidget({
    super.key,
    this.picposChrome = false,
    this.saveHandle,
  });

  /// عناوينُ مجموعات اللوحة بترتيبها.
  ///
  /// ⚠️ **مصدرٌ واحدٌ لا اثنان.** عمودُ الأرقام يُرسم في غلاف الحوار والجسمُ
  /// يُبنى في الحالة، وهما موضعان لا يرى أحدُهما الآخر — فلو كُتبت العناوينُ
  /// مرّتين لانحرف العمودُ عن اللوحة أوّلَ ما تُضاف مجموعة. الحالةُ تبني
  /// مجموعاتِها من هذه القائمة، والحوارُ يرسم أرقامَه منها.
  static List<String> get picposGroupLabels => [
    tr('هويّة الشركة'),
    tr('البيانات الأساسية'),
    tr('ما يظهر في الفاتورة'),
  ];

  @override
  ConsumerState<CompanyInfoWidget> createState() => _CompanyInfoWidgetState();
}

class _CompanyInfoWidgetState extends ConsumerState<CompanyInfoWidget> {
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _taxIdController = TextEditingController();
  // الاسمُ الإنجليزيُّ والسجلُّ التجاريّ — يحفظهما معالجُ الإعداد في
  // `company_name_en` / `company_cr_number`، وتطبعهما المطبوعاتُ
  // (‏`domain/printing/company_identity.dart`).
  final _nameEnController = TextEditingController();
  final _crNumberController = TextEditingController();
  final _emailController = TextEditingController();
  final _phone2Controller = TextEditingController();
  final _footerController = TextEditingController();
  bool _showLogo = false;
  bool _showTaxDetails = true;
  bool _showQrCode = true;

  /// هل قُرئت الحقولُ الإضافيّةُ من `getReceiptSettings()` بنجاح؟
  ///
  /// ⚠️ **شرطٌ للحفظ لا زينة.** القراءةُ داخلَ `try/catch`، فلو أخفقت بقيت
  /// المتحكّماتُ فارغةً — وحفظٌ يمرّرها عندئذٍ **يمسح** البريدَ والهاتفَ
  /// الثانيَ ورسالةَ الشكر التي كانت محفوظة. وقبل هذا التعديل لم يكن الحفظُ
  /// يمسّها أصلاً فما كان يضيع شيء. فلا تُمرَّر إلّا إن قُرئت.
  bool _extrasLoaded = false;

  Uint8List? _selectedLogo;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    widget.saveHandle?.register(_saveSettings);
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    final name = await settingsRepo.getSetting('company_name');
    final address = await settingsRepo.getSetting('company_address');
    final phone = await settingsRepo.getSetting('company_phone');
    final taxId = await settingsRepo.getSetting('company_tax_id');
    final nameEn = await settingsRepo.getSetting('company_name_en');
    final crNumber = await settingsRepo.getSetting('company_cr_number');

    String email = '';
    String phone2 = '';
    String footer = '';
    try {
      final rs = await settingsRepo.getReceiptSettings();
      final logoData = rs['logoImage'];
      if (logoData != null && logoData is Uint8List && logoData.isNotEmpty) {
        _selectedLogo = logoData;
      }
      // القيمُ التي كانت تُحفَظ ولا تُعرَض — تُقرأ من نفس المصدر الذي يقرأ
      // منه الطابعُ، فلا يظهر في الحوار غيرُ ما يُطبَع.
      email = (rs['companyEmail'] ?? '').toString();
      phone2 = (rs['companyPhone2'] ?? '').toString();
      footer = (rs['footerText'] ?? '').toString();
      _showLogo = rs['showLogo'] == true;
      _showTaxDetails = rs['showTaxDetails'] != false;
      _showQrCode = rs['showQrCode'] != false;
      _extrasLoaded = true;
    } catch (_) {}

    if (mounted) {
      setState(() {
        _nameController.text = name ?? '';
        _addressController.text = address ?? '';
        _phoneController.text = phone ?? '';
        _taxIdController.text = taxId ?? '';
        _nameEnController.text = nameEn ?? '';
        _crNumberController.text = crNumber ?? '';
        _emailController.text = email;
        _phone2Controller.text = phone2;
        _footerController.text = footer;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    widget.saveHandle?.register(null);
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _taxIdController.dispose();
    _nameEnController.dispose();
    _crNumberController.dispose();
    _emailController.dispose();
    _phone2Controller.dispose();
    _footerController.dispose();
    super.dispose();
  }

  /// جسمُ لوحة `PANELS.company` — ثلاثُ مجموعاتٍ كما في التصميم.
  ///
  /// ⚠️ **وحقلان من التصميم غائبان عن عمد**: «الاسم القانوني» و«السجل
  /// التجاري» **لا عمودَ لهما** في `CompanySettings`. وإضافتُهما هجرةُ
  /// قاعدةٍ لا حقلاً في نموذج، فحقلٌ لا يُحفَظ أسوأُ من غيابه. بقيّةُ حقول
  /// التصميم كلُّها أعمدةٌ قائمةٌ يحفظها `saveReceiptSettings`.
  ///
  /// و«رسالة الشكر» في التصميم مفتاحٌ، وهي في القاعدة **نصٌّ** (`footerText`)
  /// — فرُسمت حقلَ نصٍّ لا مفتاحاً: مفتاحٌ يخفي النصَّ الذي يُطبَع فعلاً.
  ///
  /// تحديثٌ: «السجل التجاري» والاسمُ الإنجليزيُّ صارا حقلَين هنا، يُحفَظان
  /// في جدول الإعدادات (`company_cr_number` · `company_name_en`) — لا عمودَ
  /// ولا هجرة — كما يكتبهما معالجُ الإعداد، وتطبعهما المطبوعات.
  List<PicPosPanelGroup> _picposGroups() {
    return [
      PicPosPanelGroup(
        label: CompanyInfoWidget.picposGroupLabels[0],
        hint: tr('تظهر في ترويسة كل فاتورة وتقرير مطبوع'),
        child: _buildLogoSection(),
      ),
      PicPosPanelGroup(
        label: CompanyInfoWidget.picposGroupLabels[1],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PicPosDialogRow(children: [
              _field(_nameController, tr('الاسم التجاري'),
                  PhosphorIconsBold.buildings),
              _field(_taxIdController, tr('الرقم الضريبي'),
                  PhosphorIconsBold.identificationCard),
            ]),
            const SizedBox(height: 12),
            PicPosDialogRow(children: [
              _field(_nameEnController, tr('الاسم بالإنجليزية'),
                  PhosphorIconsBold.buildings,
                  key: const Key('company_name_en_field')),
              _field(_crNumberController, tr('السجل التجاري'),
                  PhosphorIconsBold.identificationBadge,
                  key: const Key('company_cr_number_field')),
            ]),
            const SizedBox(height: 12),
            PicPosDialogRow(children: [
              _field(_phoneController, tr('الهاتف'), PhosphorIconsBold.phone),
              _field(_phone2Controller, tr('هاتف ثانٍ'),
                  PhosphorIconsBold.phoneCall),
            ]),
            const SizedBox(height: 12),
            PicPosDialogRow(children: [
              _field(_emailController, tr('البريد الإلكتروني'),
                  PhosphorIconsBold.envelope),
              _field(_addressController, tr('العنوان الكامل'),
                  PhosphorIconsBold.mapPin),
            ]),
          ],
        ),
      ),
      PicPosPanelGroup(
        label: CompanyInfoWidget.picposGroupLabels[2],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PicPosPanelBox(
              children: [
                SettingsSwitchRow(
                  first: true,
                  icon: PhosphorIconsBold.image,
                  title: tr('شعار الشركة'),
                  sub: tr('يُطبَع في ترويسة الفاتورة'),
                  value: _showLogo,
                  onChanged: (v) => setState(() => _showLogo = v),
                ),
                SettingsSwitchRow(
                  icon: PhosphorIconsBold.receipt,
                  title: tr('الرقم الضريبي'),
                  sub: tr('إلزامي للفاتورة الإلكترونية'),
                  value: _showTaxDetails,
                  onChanged: (v) => setState(() => _showTaxDetails = v),
                ),
                SettingsSwitchRow(
                  icon: PhosphorIconsBold.qrCode,
                  title: tr('رمز QR'),
                  sub: tr('يُولَّد على الفاتورة المطبوعة'),
                  value: _showQrCode,
                  onChanged: (v) => setState(() => _showQrCode = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _field(_footerController, tr('رسالة التذييل'),
                PhosphorIconsBold.chatText),
          ],
        ),
      ),
    ];
  }

  Widget _field(TextEditingController c, String label, IconData icon,
      {Key? key}) {
    return TextField(
      key: key,
      controller: c,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        isDense: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    if (widget.picposChrome) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: picposPanelBody(_picposGroups()),
      );
    }

    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Company Logo Section
            _buildLogoSection(),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration:  InputDecoration(
                labelText: tr('اسم الشركة'),
                prefixIcon: const Icon(PhosphorIconsBold.buildings),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _addressController,
              decoration:  InputDecoration(
                labelText: tr('العنوان'),
                prefixIcon: const Icon(PhosphorIconsBold.mapPin),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              decoration:  InputDecoration(
                labelText: tr('رقم الهاتف'),
                prefixIcon: const Icon(PhosphorIconsBold.phone),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _taxIdController,
              decoration:  InputDecoration(
                labelText: tr('الرقم الضريبي'),
                prefixIcon: const Icon(PhosphorIconsBold.identificationCard),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('company_name_en_field'),
              controller: _nameEnController,
              decoration: InputDecoration(
                labelText: tr('الاسم بالإنجليزية'),
                prefixIcon: const Icon(PhosphorIconsBold.buildings),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('company_cr_number_field'),
              controller: _crNumberController,
              decoration: InputDecoration(
                labelText: tr('السجل التجاري'),
                prefixIcon: const Icon(PhosphorIconsBold.identificationBadge),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _saveSettings,
                child:  Text(tr('حفظ التغييرات')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogoSection() {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        // ⚠️ كان `AppColors.surface` — ثابتٌ فاتحٌ لا يتبع الثيم، فيظهر
        //    الصندوقُ **أبيضَ على خلفيّةٍ داكنة** (بلاغُ المالك بالصورة
        //    2026-08-25). و`picposField` تتبع الوضعَين.
        color: context.picposField,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        children: [
           Row(
            children: [
              const Icon(PhosphorIconsBold.image, color: AppColors.primary, size: IconScale.action),
              const SizedBox(width: 8),
              Text(tr('شعار الشركة'), style: AppTypography.h4),
            ],
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _pickLogo,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                // ⚠️ **أبيضُ هنا مشروطٌ لا مطلق.** شعارُ الشركة PNG بخلفيّةٍ
                //    شفّافةٍ غالباً وأغلبُ الشعارات داكنةُ الحبر — فعرضُها
                //    على أرضيّةٍ داكنةٍ يخفيها. فالأبيضُ يبقى **تحت الصورة
                //    وحدَها**؛ أمّا الحالةُ الفارغةُ (‏«اضغط لاختيار») فتتبع
                //    الثيم، وهي التي كانت تظهر مربّعاً أبيضَ فاقعاً في الوضع
                //    الغامق — بلاغُ المالك بالصورة 2026-08-25.
                color: _selectedLogo != null
                    ? Colors.white
                    : context.picposCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: context.picposHairline,
                  width: 2,
                  style: BorderStyle.solid,
                ),
              ),
              child: _selectedLogo != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_selectedLogo!, fit: BoxFit.contain),
                    )
                  : FutureBuilder<String?>(
                      future: settingsRepo.getSetting('company_logo'),
                      builder: (ctx, snap) {
                        if (snap.hasData &&
                            snap.data != null &&
                            snap.data!.isNotEmpty) {
                          try {
                            final logoBytes = Uint8List.fromList(
                              snap.data!.codeUnits,
                            );
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                logoBytes,
                                fit: BoxFit.contain,
                              ),
                            );
                          } catch (_) {}
                        }
                        return  Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              PhosphorIconsBold.uploadSimple,
                              size: 32,
                              color: context.picposMuted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr('اضغط لاختيار'),
                              style: TextStyle(
                                fontSize: FontScale.caption,
                                color: context.picposMuted,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
          if (_selectedLogo != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => _selectedLogo = null),
              icon: const Icon(
                PhosphorIconsBold.trash,
                size: IconScale.small,
                color: AppColors.error,
              ),
              label:  Text(
                tr('إزالة الشعار'),
                style: const TextStyle(color: AppColors.error),
              ),
            ),
          ],
          const SizedBox(height: 8),
           Text(
            tr('يظهر الشعار على الفواتير والإيصالات'),
            style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
          ),
        ],
      ),
    );
  }

  Future<void> _pickLogo() async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final bytes = await file.readAsBytes();
      setState(() => _selectedLogo = bytes);
    }
  }

  Future<void> _saveSettings() async {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    // Save to settings table (used by company info widget)
    await settingsRepo.saveSetting('company_name', _nameController.text);
    await settingsRepo.saveSetting('company_address', _addressController.text);
    await settingsRepo.saveSetting('company_phone', _phoneController.text);
    await settingsRepo.saveSetting('company_tax_id', _taxIdController.text);
    await settingsRepo.saveSetting(
        'company_name_en', _nameEnController.text.trim());
    await settingsRepo.saveSetting(
        'company_cr_number', _crNumberController.text.trim());
    if (_selectedLogo != null) {
      await settingsRepo.saveSetting('company_logo', String.fromCharCodes(_selectedLogo!));
    }
    // Also sync to receiptSettings table (used by PDF/printing)
    await settingsRepo.saveReceiptSettings(
      companyName: _nameController.text,
      companyAddress: _addressController.text,
      companyPhone: _phoneController.text,
      companyPhone2: _extrasLoaded ? _phone2Controller.text : null,
      companyEmail: _extrasLoaded ? _emailController.text : null,
      taxNumber: _taxIdController.text,
      footerText: _extrasLoaded ? _footerController.text : null,
      showLogo: _extrasLoaded ? _showLogo : null,
      showTaxDetails: _extrasLoaded ? _showTaxDetails : null,
      showQrCode: _extrasLoaded ? _showQrCode : null,
      logoImage: _selectedLogo,
    );
    if (mounted) {
      AppToast.show(context, tr('تم حفظ معلومات الشركة'), type: ToastType.success);
    }
  }
}

/// Helper method to show company info in a dialog
///
/// [picpos] `true` ⇒ لوحةُ `PANELS.company` بغلاف `PicPosDialog`. الافتراضُ
/// `false` فحوارُ UralCash يبقى كما هو.
Future<void> showCompanyInfoDialog(BuildContext context,
    {bool picpos = false}) {
  if (picpos) return _showCompanyInfoPicpos(context);
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title:  Row(
        children: [
          const Icon(PhosphorIconsBold.buildings, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(tr('معلومات الشركة')),
          const Spacer(),
        ],
      ),
      content: const SizedBox(width: 450, child: CompanyInfoWidget()),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child:  Text(tr('إغلاق')),
        ),
      ],
    ),
  );
}

/// لوحةُ `PANELS.company` بغلاف PicPos.
///
/// ⚠️ **الوصلةُ تُملَك في `StatefulBuilder` لا تُبنى في كلّ إطار** — لو
/// أُنشئت داخلَ `builder` لتركت الجسمَ مسجَّلاً على وصلةٍ متروكةٍ فيموت زرُّ
/// الحفظ بعد أوّلِ إعادةِ بناء.
Future<void> _showCompanyInfoPicpos(BuildContext context) {
  final handle = PicPosBodyHandle();
  return showDialog(
    context: context,
    builder: (ctx) => ValueListenableBuilder<bool>(
      valueListenable: handle.isReady,
      builder: (_, ready, _) => PicPosDialog(
        icon: PhosphorIconsBold.buildings,
        title: tr('معلومات الشركة'),
        subtitle: tr('تظهر في ترويسة كل فاتورة وتقرير مطبوع'),
        width: 760,
        primaryAction: PicPosDialogAction(
          label: tr('حفظ البيانات'),
          icon: PhosphorIconsBold.check,
          onPressed: ready ? handle.invoke : null,
        ),
        indexLabels: CompanyInfoWidget.picposGroupLabels,
        body: [CompanyInfoWidget(picposChrome: true, saveHandle: handle)],
      ),
    ),
  ).whenComplete(handle.dispose);
}
