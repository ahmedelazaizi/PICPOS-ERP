part of 'payment_voucher_dialog.dart';

extension _PaymentVoucherDialogSectionsX on _PaymentVoucherDialogState {
  Future<void> _printA4Preview() async {
    final amount = double.tryParse(amountController.text) ?? 0;
    if (amount <= 0) {
      AppToast.show(context, tr('يرجى إدخال مبلغ صحيح للمعاينة'));
      return;
    }

    final settingsRepo = ref.read(settingsRepositoryProvider);
    final companyName = await settingsRepo.getSetting('company_name');
    final companyPhone = await settingsRepo.getSetting('company_phone');
    final companyAddress = await settingsRepo.getSetting('company_address');
    final companyTaxId = await settingsRepo.getSetting('company_tax_id');

    await VouchersPdfGenerator.printVoucher(
      voucherNumber: 'PREVIEW',
      voucherType: 'payment',
      date: DateTime.now(),
      amount: amount,
      discount: double.tryParse(discountController.text) ?? 0,
      partyName: selectedParty?.name,
      description: descriptionController.text,
      safeName: selectedSafe?.name,
      employeeName: ref.read(authProvider).user?.displayName,
      paperNumber: paymentMethod == 'check' ? paperNumberController.text : null,
      paperBankName: paymentMethod == 'check' ? paperBankController.text : null,
      paperDueDate: paymentMethod == 'check' ? paperDueDate : null,
      companyName: companyName,
      companyPhone: companyPhone,
      companyAddress: companyAddress,
      companyTaxId: companyTaxId,
      companyNameEn: await settingsRepo.getSetting('company_name_en'),
      companyCrNumber: await settingsRepo.getSetting('company_cr_number'),
    );
  }
}
