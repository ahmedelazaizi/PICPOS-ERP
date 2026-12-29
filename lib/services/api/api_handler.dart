// Main API router and GET endpoints.

// This is the core API handler that builds the shelf Router and contains
// all read-only (GET) endpoints. Write operations are delegated to
// domain-specific handlers for maintainability (PIR C-01):
//
//   - ApiSalesHandler: Sales, Returns, Held Orders, WebSocket
//   - ApiDataHandler: Expenses, Receipts, Shifts, Parties, Products,
//                     Purchases, Inventory, Treasury, Settings,
//                     Categories, Users, Warehouses, Backup
//
// Display endpoints (CFD, Menu) are still inline since they contain
// large HTML templates that don't benefit from further extraction.

import 'dart:convert';
import 'dart:async';
import '../clock/clock_skew.dart';
import 'package:crypto/crypto.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show normalizeScannedBarcode;
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/uuid_v7.dart';
import '../../core/logging/diagnostic_logger.dart';
import 'package:shelf/shelf.dart';
import 'api_errors.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:drift/drift.dart';
import '../../data/database/database.dart';
import '../../data/database/sales_employee_link.dart';
import '../../data/repositories/channel_price_book.dart';
import '../../domain/pricing/line_price_resolver.dart' show PriceChannel;
import '../network_service.dart';
import '../sync/strategies/setting_sync_strategy.dart'
    show isServerSecretSettingKey;
import 'api_auth_middleware.dart';
import 'host_cash_drawer.dart' show hostShiftDrawerDenial;
import 'lan_device_route_policy.dart';
import 'api_user_context.dart';
import 'stock_read_guard.dart';
import 'server_delivery_guard.dart';
import 'client_feature_schema_gate.dart';
import 'client_schema_gate.dart';
import '../host_voucher_feature.dart';
import 'party_visibility.dart';
import 'api_handler_base.dart' show WsSubscriberInfo, ApiHandlerBase;
import 'api_product_extras.dart';
import 'api_sales_handler.dart';
import 'server_price_discount_guard.dart' show enforceSalePriceDiscountPolicy;
import 'm1_pos_preview_policy.dart' show enforceM1PreviewPolicy;
import 'sale_line_v203_fields.dart';
import 'server_sale_unit_factor.dart';
import 'm1_pos_catalog_tax.dart';
import 'm1_pos_line_prices.dart';
import 'api_data_handler.dart';
import 'api_party_handler.dart';
import 'api_user_permissions_handler.dart';
import 'api_reports_handler.dart';
import 'api_report_views_handler.dart';
import 'api_report_schedules_handler.dart';
import 'api_report_share_handler.dart';
import '../../data/reporting/remote/report_share_wire.dart'
    show ReportShareWire;
import '../../data/reporting/remote/report_export_wire.dart'
    show ReportExportWire;
import '../../data/reporting/remote/report_schedule_wire.dart'
    show ReportScheduleWire;
import '../../data/reporting/remote/report_document_wire.dart'
    show ReportDocumentWire;
import '../../data/reporting/remote/report_library_wire.dart'
    show ReportLibraryWire;
import '../../data/reporting/remote/report_wire.dart' show ReportWire;
import 'api_delivery_notes_handler.dart';
import 'api_product_handler.dart';
import 'api_purchase_handler.dart';
import 'api_auth_handler.dart';
import 'edition_route_gate.dart' show editionInfoJson;
import 'api_password_change_handler.dart';
import 'api_approval_handler.dart';
import 'm1_shift_variance_policy.dart';
import '../printing/remote_receipt_print.dart';
import '../printing/remote_label_print.dart';
import '../printing/barcode_label_spec.dart';
import 'm1_wh/wh_http.dart';
import 'm1_wh/wh_locations.dart';
import '../../core/permissions/warehouse_permission_codes.dart';
import '../printing/terminal_printer_assignment.dart';
import '../../presentation/pos/providers/pos_closing_variance_notes.dart';
import 'mirror_console_guard.dart';
import 'host_epoch_review.dart';
import '../sync/host_data_epoch.dart';
import '../sync/host_epoch_wire.dart';
import 'server_login_throttle.dart';
import 'api_session_revocation_store.dart';
import 'api_web_session_handler.dart';
import 'confidential_read_policy.dart';
import 'm1_wh/wh_apis.dart';
import 'web_static_handler.dart';
import 'web_session_guard.dart';
import '../web_read/web_read_channel_host.dart';
import 'api_terminals_handler.dart';
import 'api_sales_conversion_handler.dart';
import 'api_voucher_handler.dart';
import 'api_display_handler.dart';
import 'table_bill_html.dart';
import 'table_bill_token.dart';
import '../guest_order_requests.dart';
import '../guest_order_approval.dart';
import '../../core/permissions/permission_codes.dart';
import '../table_session_service.dart';
import '../../core/config/app_config.dart';
import '../manufacturing_sync_tables.dart';
import '../sync/retired_sync_tables.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/shift_closing_snapshot.dart';
import '../../domain/usecases/sales/calculate_invoice_totals_usecase.dart';
import '../../domain/printing/cash_tender_tag.dart';
import 'm1_cash_tender_guard.dart';
import '../../domain/models/line_config.dart' show lineTitle;
import '../../domain/models/return_refund_calculator.dart';
import '../../data/database/return_line_tax_prorator.dart';
import '../tables_net/table_branch_gate.dart';
import '../tables_net/table_wire.dart';
import '../tables_net/table_kitchen_commands.dart';
import '../tables_net/table_payment_commands.dart';
import '../tables_net/table_command_service.dart';
import '../../data/database/pg_config.dart';
import '../../data/database/permission_grant_mode.dart';
import 'api_request_branch.dart';
import '../../core/i18n/tr.dart';

// Route registration and GET handlers live in routes/ (parts of this library,
// so the private `_` members stay shared). See each file header.
part 'routes/api_routes_read.dart';
part 'routes/api_routes_write.dart';
part 'routes/api_routes_user_permissions.dart';
part 'routes/api_routes_reports.dart';
part 'routes/api_routes_delivery_notes.dart';
part 'routes/api_routes_sales_conversion.dart';
part 'routes/api_routes_auth_public.dart';
part 'routes/api_routes_m1_wh.dart';
part 'routes/api_routes_m1_pos.dart';
part 'routes/api_routes_m1_pos_returns.dart';
part 'routes/api_routes_m1_printing.dart';
part 'routes/api_routes_m1_label_printing.dart';
part 'routes/api_routes_tables.dart';
part 'routes/api_routes_m1_tables.dart';
part 'data/api_data_m1_pos_shifts.dart';
part 'data/api_data_m1_pos_shift_support.dart';
part 'routes/api_routes_m1_pos_holds.dart';
part 'routes/api_routes_m1_pos_holds_pricing.dart';
part 'routes/api_get_catalog.dart';
part 'routes/api_get_system.dart';
part 'routes/api_get_treasury.dart';
part 'routes/api_get_documents.dart';
part 'routes/api_get_directory.dart';
part 'routes/api_get_users.dart';
part 'routes/api_users_feed_scope.dart';
part 'routes/api_table_guest_routes.dart';
part 'routes/api_branch_scope.dart';
part 'routes/api_sync_pull_tables.dart';
part 'routes/api_get_sync_pull.dart';
part 'routes/api_helpers.dart';
part 'routes/api_handler_notes.dart';

/// Test-only fault injection point for deterministic close recovery tests.
@visibleForTesting
String? debugM1PosShiftFailPhase;

/// REST API handler for embedded server.
/// Exposes read-only endpoints for products, categories, units,
/// and delegates write endpoints to domain handlers.
class ApiHandler {
  final AppDatabase _db;

  /// Spec 129 F1: connected WebSocket clients mapped to structured
  /// [WsSubscriberInfo] (mode + branchId + deviceId). Mirror subscribers
  /// always have `branchId == null` and receive every broadcast.
  final Map<WebSocketChannel, WsSubscriberInfo> _wsClients = {};

  /// Sub-handlers for domain-specific operations
  late final ApiSalesHandler _sales;
  late final ApiDataHandler _data;
  late final ApiPartyHandler _parties;
  late final ApiProductHandler _products;
  late final ApiPurchaseHandler _purchases;
  late final ApiAuthHandler _auth;
  late final ApiPasswordChangeHandler _passwordChange;
  late final ApiApprovalHandler _approvals;
  // الويب: لا يرث ApiHandlerBase (كي لا يُسجَّل _registeredInstance).
  late final ApiWebSessionHandler _webSession;
  late final WebReadChannelHost _webRead;
  late final ApiTerminalsHandler _terminals;
  late final ApiVoucherHandler _vouchers;
  late final ApiDisplayHandler _display;

  // Restaurant tables (routes/api_routes_tables.dart).
  late final TableCommandService _tableCommands =
      TableCommandService(_db, onCommitted: _publishTableChanges);
  late final TablePaymentApi? _wiredTablePayments =
      TablePaymentCommands(_db, onCommitted: _publishTableChanges);
  late final TableKitchenApi? _wiredTableKitchen =
      TableKitchenCommands(_db, onCommitted: _publishTableChanges);

  /// م3-9: مجلد بناء الويب لتقديمه من نفس الأصل (null = لا تقديم).
  final String? _webStaticDir;

  ApiHandler(this._db, {String? webStaticDir}) : _webStaticDir = webStaticDir {
    _sales = ApiSalesHandler(_db, _wsClients);
    _data = ApiDataHandler(_db, _wsClients);
    _parties = ApiPartyHandler(_db, _wsClients);
    _products = ApiProductHandler(_db, _wsClients);
    _purchases = ApiPurchaseHandler(_db, _wsClients);
    _auth = ApiAuthHandler(_db, _wsClients);
    _passwordChange = ApiPasswordChangeHandler(_db, _wsClients);
    _approvals = ApiApprovalHandler(_db, _wsClients);
    MirrorConsole.configure(_db);
    HostDataEpoch.configure(_db);
    ServerLoginThrottle.configure(_db); // FLEET-6: lockouts survive a restart
    ApiSessionRevocationStore.configure(_db); // INT-13: so do revocations
    _webSession = ApiWebSessionHandler(_db);
    WebSessionGuard.configure(_db);
    _webRead = WebReadChannelHost(_db);
    _terminals = ApiTerminalsHandler(_db, _wsClients);
    _vouchers = ApiVoucherHandler(_db, _wsClients);
    _display = ApiDisplayHandler(_db);
  }

  // Spec 029 / US3 Bug A: admin self-heal, once per process (see api_handler_notes.dart).
  bool _adminSelfHealRan = false;

  /// عدد صفوف `IS NULL` في آخر سحب محصور — منفذ قياس للاختبار.
  /// `debugPrint` وحده لا يكفي: يُخنق تحت الحمل، فـ«صفر سطر في السجل»
  /// ليس دليلاً بلا هذا العدّاد.
  @visibleForTesting
  static int debugLastNullBranchRowCount = 0;

  /// يُفرِّغ خانق السجلّ. الخريطة ساكنة فتعيش عبر اختبارات العملية الواحدة،
  /// فبدون هذا يقرأ اختبارُ «أول قياس» أثرَ اختبار سابق.
  @visibleForTesting
  static void debugResetNullBranchLogThrottle() =>
      _lastLoggedNullBranchRows.clear();

  /// Spec 151 P1-8b: must stay IDENTICAL to DeltaPullService.branchScopedPullTables (see api_handler_notes.dart).
  @visibleForTesting
  static Set<String> get transactionalPullTablesForTest =>
      ApiHandlerSyncPullTables._transactionalPullTables;

  /// Build the shelf Router with all API endpoints.
  /// Registration order matters (first match wins; catch-all is last).
  Router buildRouter() {
    final router = Router();

    _registerReadRoutes(router);
    _registerM1PosRoutes(router);
    _registerM1PrintingRoutes(router);
    _registerTableRoutes(router);
    _registerM1TableRoutes(router);
    _registerWriteRoutes(router);
    _registerAdminWriteRoutes(router);
    _registerUserPermissionRoutes(router);
    _registerReportRoutes(router);
    _registerDeliveryNoteRoutes(router);
    _registerSalesConversionRoutes(router);
    _registerAuthSyncRoutes(router);
    _registerWarehouseRoutes(router);
    _registerPublicRoutes(router);

    return router;
  }

  /// Public: broadcast a data_changed event to the WebSocket clients (see api_handler_notes.dart).
  void broadcastChange(String table, {int? branchId}) {
    _data.broadcast(table, branchId: branchId);
  }
}
