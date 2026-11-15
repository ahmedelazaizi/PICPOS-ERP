/// Drawer-opening trigger groups shared by both POS implementations.
enum DrawerTrigger {
  sale,
  cashFlow,
  voucher,
  refund,
  shiftClose,
  shiftOpen,
  manual,
}

/// Pure drawer policy. Manual opens require permission but ignore automation settings.
bool shouldOpenDrawer({
  required DrawerTrigger trigger,
  required bool enabled,
  String? paymentMethod,
  double cashAmount = 0,
  bool permissionGranted = true,
  bool shiftOpenEnabled = false,
}) {
  if (trigger == DrawerTrigger.manual) return permissionGranted;
  if (!enabled) return false;
  if (trigger == DrawerTrigger.shiftOpen) return shiftOpenEnabled;
  if (trigger == DrawerTrigger.sale) {
    return (paymentMethod == 'cash') ||
        (paymentMethod == 'mixed' && cashAmount > 0);
  }
  return trigger == DrawerTrigger.cashFlow ||
      trigger == DrawerTrigger.voucher ||
      trigger == DrawerTrigger.refund ||
      trigger == DrawerTrigger.shiftClose;
}
