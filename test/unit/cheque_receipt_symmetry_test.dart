// Spec 133 / FR-012 — Cheque receipt voucher symmetry guard.
//
// The double-credit bug (field-confirmed on build 3.1.0+202) was rooted
// in an asymmetry between the receipt-voucher pipeline and the
// payment-voucher pipeline: createPaymentVoucher accepted skipJournalEntry
// / skipSafeTransaction + the wire carried paperType, while
// createReceiptVoucher and its wire path did not. Result: a cheque
// receipt produced two customer-credit JEs (one from the voucher path,
// one from the commercial-papers autopost).
//
// This grep-style test pins the symmetry: any future regression that
// removes `paperType` from the client interceptor, the server proxy, or
// the server-side `postReceipt` handler will fail this test before it
// ships. Mirrors the orchestrator_gate_predicate_test.dart pattern.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../helpers/library_source.dart';
import '../helpers/api_data_handler_source.dart';

void main() {
  group('Cheque receipt symmetry guard (Spec 133 / FR-012)', () {
    test(
      'cwi_commerce.dart::createReceipt accepts paperType and forwards it',
      () {
        final source = File('lib/services/interceptor/cwi_commerce.dart')
            .readAsStringSync();

        // The method exists.
        expect(
          source,
          contains('static Future<int?> createReceipt('),
          reason: 'createReceipt method must remain on _CwiCommerce. '
              'Spec 133 routes the cheque indicator through it.',
        );

        // The signature accepts paperType.
        final sigRegion =
            _methodRegion(source, 'static Future<int?> createReceipt(');
        expect(
          sigRegion,
          contains('String? paperType'),
          reason: 'createReceipt must accept `String? paperType` so the '
              'dialog can flag cheque receipts. Spec 133 Commit B added '
              'this; mirror createExpense which already has it.',
        );

        // The payload carries paperType (non-null, non-empty).
        expect(
          sigRegion,
          contains("'paperType': paperType"),
          reason: 'createReceipt must include paperType in the _tryOrQueue '
              'payload so outbox replays carry the cheque flag.',
        );

        // The serverCall forwards paperType.
        expect(
          sigRegion,
          contains('paperType: paperType'),
          reason: 'createReceipt must forward paperType to '
              '_proxy.submitReceipt — otherwise the wire reaches the server '
              'with paperType=null and the duplicate JE bug returns.',
        );
      },
    );

    test(
      'server_proxy.dart::submitReceipt accepts paperType and sends it on the wire',
      () {
        final source =
            readLibrarySource('lib/services/server_proxy.dart');

        expect(
          source,
          contains('Future<int?> submitReceipt('),
          reason: 'submitReceipt must remain on ServerProxy.',
        );

        final sigRegion = _methodRegion(source, 'Future<int?> submitReceipt(');
        expect(
          sigRegion,
          contains('String? paperType'),
          reason: 'submitReceipt must accept paperType (Spec 133 Commit B).',
        );

        expect(
          sigRegion,
          contains("'paperType': paperType"),
          reason: 'submitReceipt must include paperType in the POST '
              '/api/receipts JSON body. Same shape as submitExpense '
              'established for Spec 081.',
        );
      },
    );

    test(
      'api_data_handler.dart::postReceipt reads paperType and computes the skip flag',
      () {
        final source = readApiDataHandlerSource();

        expect(
          source,
          contains('postReceipt'),
          reason: 'postReceipt endpoint handler must exist on _ApiDataHandler.',
        );

        // Locate the postReceipt method body and search within it.
        final methodRegion =
            _methodRegion(source, 'Future<Response> postReceipt(');
        expect(methodRegion, isNotEmpty,
            reason: 'postReceipt method signature must exist.');

        expect(
          methodRegion,
          contains("data['paperType']"),
          reason: 'postReceipt must read paperType from the request body. '
              'Without this, the server cannot skip the cash-leg JE for '
              'cheque receipts and the duplicate JE bug returns server-side.',
        );

        expect(
          methodRegion,
          contains('skipJournalEntry'),
          reason: 'postReceipt must pass skipJournalEntry to '
              'db.createReceiptVoucher when the receipt is a cheque.',
        );

        expect(
          methodRegion,
          contains('skipSafeTransaction'),
          reason: 'postReceipt must pass skipSafeTransaction to '
              'db.createReceiptVoucher when the receipt is a cheque.',
        );
      },
    );

    test(
      'treasury_dao.dart::createReceiptVoucher exposes skipJournalEntry + skipSafeTransaction',
      () {
        final source = File('lib/data/database/daos/treasury_voucher_dao.dart')
            .readAsStringSync();

        final sigRegion =
            _methodRegion(source, 'Future<int> createReceiptVoucher(');
        expect(sigRegion, isNotEmpty,
            reason: 'createReceiptVoucher must exist on the DAO.');

        expect(
          sigRegion,
          contains('bool skipJournalEntry'),
          reason: 'createReceiptVoucher must accept skipJournalEntry — '
              'symmetric with createPaymentVoucher (Spec 081). Spec 133 '
              'depends on the caller (repo + server handler) passing this '
              'true for cheque receipts.',
        );

        expect(
          sigRegion,
          contains('bool skipSafeTransaction'),
          reason: 'createReceiptVoucher must accept skipSafeTransaction.',
        );
      },
    );

    test(
      'treasury_repository_impl.dart::createReceiptVoucher detects isCheckPayment',
      () {
        final source =
            File('lib/data/repositories/treasury_repository_impl.dart')
                .readAsStringSync();

        // The createReceiptVoucher impl (not the createPaymentVoucher one).
        final methodRegion =
            _methodRegion(source, 'Future<int> createReceiptVoucher(');
        expect(methodRegion, isNotEmpty);

        expect(
          methodRegion,
          contains("paperType == 'cheque'"),
          reason: 'repo createReceiptVoucher must derive isCheckPayment '
              "from paperType. Spec 133 Commit A's contract.",
        );

        expect(
          methodRegion,
          contains('skipJournalEntry: isCheckPayment'),
          reason: 'repo createReceiptVoucher must pass isCheckPayment '
              'into the DAO skip flag.',
        );

        expect(
          methodRegion,
          contains('skipSafeTransaction: isCheckPayment'),
          reason: 'repo createReceiptVoucher must pass isCheckPayment '
              'into the DAO skip flag.',
        );
      },
    );

    test(
      'receipt_voucher_dialog.dart runs the FR-013 pre-flight before any write',
      () {
        final source = File(
                'lib/presentation/treasury/widgets/receipt_voucher_dialog.dart')
            .readAsStringSync();

        expect(
          source,
          contains('ChequeReceiptPreflight.validate'),
          reason: 'dialog must call ChequeReceiptPreflight.validate before '
              'any write so the operator gets a clear Arabic message when '
              'Notes Receivable or the customer sub-account is unmapped, '
              'instead of a silent zero-credit. FR-013.',
        );

        expect(
          source,
          contains("paperType: paymentMethod == 'check' ? 'cheque' : null"),
          reason: 'dialog must thread paperType into '
              'ClientWriteInterceptor.createReceipt for the cheque path. '
              'Without this the wire carries paperType=null and the bug '
              'returns end-to-end.',
        );
      },
    );
  });
}

/// The method that starts at [needle], up to its own closing brace (the first
/// `}` alone on a line at the declaration's indentation), so a marker in a
/// neighbouring method cannot satisfy an assertion. No fixed character window:
/// a CRLF checkout is longer than an LF one. Empty when not found.
String _methodRegion(String source, String needle) {
  final idx = source.indexOf(needle);
  if (idx < 0) return '';
  final lineStart = source.lastIndexOf('\n', idx) + 1;
  final indent =
      RegExp(r'[ \t]*').matchAsPrefix(source, lineStart)!.group(0)!;
  final closing = RegExp('^$indent\\}\\r?\$', multiLine: true)
      .allMatches(source, idx)
      .firstOrNull;
  return closing == null ? '' : source.substring(idx, closing.end);
}
