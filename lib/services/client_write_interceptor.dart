import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:io' show SocketException;
import 'package:http/http.dart' as http show ClientException;
import 'package:uuid/uuid.dart';
import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, StringExpressionOperators, Value, Variable;
import 'host_voucher_feature.dart';
import 'server_proxy.dart';
import 'server_rejected_exception.dart';
import 'cheque_receipt_service.dart';
import 'voucher_allocation_reply.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart'
    show VoucherAllocationGuardRow;
import 'pos_customer_receipt_rules.dart'
    show PosReceiptRejected, PosReceiptUnconfirmed;
import 'pos_customer_payment_rules.dart';
import 'customer_refund_service.dart'
    show CustomerRefundException, kCustomerRefundCategory;
export 'server_rejected_exception.dart';
import 'interceptor/pre_init_write_buffer.dart';
import 'delta_pull_service.dart';
import 'document_global_id.dart';
import 'offline_sync_worker.dart';
import 'outbox_conflict_policy.dart';
import 'tables_net/table_replica_sync.dart';
import 'tables_net/table_sale_outcome.dart';
import 'tables_net/table_wire.dart'
    show TableApiException, TableErrorCode, kSaleTablePaymentGidsField;
import 'write_router.dart';
import 'sync/host_epoch_follow.dart';
import 'sync/host_epoch_wire.dart' show kHostDataRestoredCode;
import 'sync/sent_ledger.dart';
import 'mirror_connectivity.dart';
import 'approval/approval_proof_carrier.dart';
import 'auth/remote_password_reset.dart';
import '../core/constants/app_constants.dart';
import '../core/constants/payment_methods.dart' show isBankPaymentMethod;
import '../core/i18n/tr.dart';
import '../core/logging/diagnostic_logger.dart';
import '../data/database/cash_customer_balance_guard.dart';
import '../data/database/database.dart';
import '../data/database/sync_interceptor.dart';
import '../domain/models/exchange_sync_payload.dart';
import '../domain/models/loyalty_redeem_rules.dart' show loyaltyOnlineOnlyMessage;
import '../domain/models/import_purchase_plan.dart';
import '../domain/repositories/purchases_repository.dart' show kPurchaseDateField;

/// Intercepts write operations in client mode and routes them through
/// ServerProxy to the server's API.
///
/// **Offline-First**: If the server is unreachable the operation is queued
/// in [SyncOutbox] and replayed by [OfflineSyncWorker] when connectivity
/// is restored. The implementation is split into focused domain parts below;
/// this entrypoint keeps the public import path unchanged.
part 'interceptor/cwi_core_support.dart';
part 'interceptor/cwi_late_refusal.dart';
part 'interceptor/cwi_core.dart';
part 'interceptor/cwi_commerce.dart';
part 'interceptor/cwi_catalog.dart';
part 'interceptor/cwi_catalog_products.dart';
part 'interceptor/cwi_catalog_operations.dart';
part 'interceptor/cwi_trading.dart';
part 'interceptor/cwi_trading_sales.dart';
part 'interceptor/cwi_trading_inventory.dart';
part 'interceptor/cwi_trading_papers.dart';
part 'interceptor/cwi_trading_purchases.dart';
part 'interceptor/cwi_sync.dart';
part 'interceptor/cwi_sync_foundation.dart';
part 'interceptor/cwi_sync_catalog.dart';
part 'interceptor/cwi_sync_orders.dart';
part 'interceptor/cwi_admin.dart';
part 'interceptor/cwi_vouchers.dart';
part 'interceptor/cwi_voucher_allocations.dart';
part 'interceptor/cwi_unsent_vouchers.dart';
part 'interceptor/cwi_pos_receipt.dart';
part 'interceptor/cwi_pos_payment.dart';
part 'interceptor/cwi_inventory_locations.dart';
