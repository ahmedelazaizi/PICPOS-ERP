import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/pos_terminal_registration_service.dart';
import '../repositories/payment_numbering.dart';
import 'providers.dart';

final paymentNumberAllocatorProvider = Provider<Future<String> Function()>((
  ref,
) {
  return () async => allocatePaymentNumber(
    ref.read(databaseProvider),
    branchId: await ref.read(activeBranchIdProvider.future),
    terminalId: PosTerminalRegistrationService.instance.getCurrentTerminalId(),
  );
});
