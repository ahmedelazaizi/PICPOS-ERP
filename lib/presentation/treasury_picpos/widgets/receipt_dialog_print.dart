// طباعةُ السند المحفوظ ومعاينتُه، وخزنةُ الشيك الضمنية — فُصلت عن
// حواري القبض والصرف.
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/providers.dart';
import '../../../services/generators/generators.dart';

/// معاينةُ A4 لسندٍ لم يُحفَظ؛ [voucherType]: `receipt` | `payment`.
Future<void> printVoucherPreview(
  WidgetRef ref, {
  required String voucherType,
  required double amount,
  required double discount,
  required String? partyName,
  required String description,
  required String? safeName,
  String? paperNumber,
  String? paperBankName,
  DateTime? paperDueDate,
}) async {
  final settingsRepo = ref.read(settingsRepositoryProvider);
  final companyName = await settingsRepo.getSetting('company_name');
  final companyPhone = await settingsRepo.getSetting('company_phone');
  final companyAddress = await settingsRepo.getSetting('company_address');
  final companyTaxId = await settingsRepo.getSetting('company_tax_id');

  await VouchersPdfGenerator.printVoucher(
    voucherNumber: 'PREVIEW',
    voucherType: voucherType,
    date: DateTime.now(),
    amount: amount,
    discount: discount,
    partyName: partyName,
    description: description,
    safeName: safeName,
    employeeName: ref.read(authProvider).user?.displayName,
    paperNumber: paperNumber,
    paperBankName: paperBankName,
    paperDueDate: paperDueDate,
    companyName: companyName,
    companyPhone: companyPhone,
    companyAddress: companyAddress,
    companyTaxId: companyTaxId,
    companyNameEn: await settingsRepo.getSetting('company_name_en'),
    companyCrNumber: await settingsRepo.getSetting('company_cr_number'),
  );
}

/// [printMode]: `none` | `thermal` | `a4`.
Future<void> printSavedVoucher(
  WidgetRef ref, {
  required String voucherType,
  required String printMode,
  required String voucherNumber,
  required double amount,
  required double discount,
  required Party? party,
  required String description,
  required String? safeName,
  required String? employeeName,
  String? paperNumber,
  String? paperBankName,
  DateTime? paperDueDate,
}) async {
  if (printMode == 'none') return;
  final settingsRepo = ref.read(settingsRepositoryProvider);
  final companyName = await settingsRepo.getSetting('company_name');
  final companyPhone = await settingsRepo.getSetting('company_phone');
  final companyAddress = await settingsRepo.getSetting('company_address');
  final companyTaxId = await settingsRepo.getSetting('company_tax_id');

  if (printMode == 'thermal') {
    await ThermalVoucherGenerator.printVoucher(
      voucherNumber: voucherNumber,
      voucherType: voucherType,
      date: DateTime.now(),
      amount: amount,
      companyName: companyName,
      companyPhone: companyPhone,
      companyAddress: companyAddress,
      partyName: party?.name,
      partyPhone: party?.phone,
      description: description,
      safeName: safeName,
      employeeName: employeeName,
    );
  } else if (printMode == 'a4') {
    await VouchersPdfGenerator.printVoucher(
      voucherNumber: voucherNumber,
      voucherType: voucherType,
      date: DateTime.now(),
      amount: amount,
      discount: discount,
      partyName: party?.name,
      description: description,
      safeName: safeName,
      employeeName: employeeName,
      paperNumber: paperNumber,
      paperBankName: paperBankName,
      paperDueDate: paperDueDate,
      companyName: companyName,
      companyPhone: companyPhone,
      companyAddress: companyAddress,
      companyTaxId: companyTaxId,
      companyNameEn: await settingsRepo.getSetting('company_name_en'),
      companyCrNumber: await settingsRepo.getSetting('company_cr_number'),
    );
  }
}

/// Spec 108 (C) — سندُ شيكٍ بحسابٍ مقابلٍ صريح بلا خزنة مختارة: خزنةُ البنك
/// إن كان الحساب بنكياً، وإلا أيُّ خزنة نقدية افتراضية.
Future<SafeData?> chequeDefaultSafe(AppDatabase db, Account account) async {
  Safe? autoSafe;
  final code = account.code;
  // The seed COA puts bank under 1113 and click under 1121 style codes.
  if (code.startsWith('1113') || code.startsWith('111-')) {
    autoSafe = await db.getDefaultSafeByType('bank');
  }
  autoSafe ??= await db.getDefaultSafeByType('cash');
  if (autoSafe == null) return null;
  debugPrint('[RECEIPT-VOUCHER] auto-resolved safeId=${autoSafe.id} '
      '(type=${autoSafe.safeType}) for cheque with explicit account '
      'code=$code');
  return SafeData(
    id: autoSafe.id,
    name: autoSafe.name,
    safeType: autoSafe.safeType,
    balance: autoSafe.balance,
    isDefault: autoSafe.isDefault,
    isActive: autoSafe.isActive,
    bankName: autoSafe.bankName,
    accountNumber: autoSafe.accountNumber,
    costCenterId: autoSafe.costCenterId,
    branchId: autoSafe.branchId,
    linkedAccountId: autoSafe.linkedAccountId,
  );
}
