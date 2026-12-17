// ignore_for_file: avoid_dynamic_calls
import 'dart:convert';
import 'e_invoice_transmission_blocked.dart';
import 'e_invoice_safe_client.dart';
import 'package:http/http.dart' as http;
import 'eta_document_builder.dart';
import 'eta_payload_adapter.dart';
import 'eta_response_parser.dart';
import 'eta_signer.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ETA EGYPT E-INVOICING SERVICE — منظومة الفاتورة الإلكترونية المصرية
// ═══════════════════════════════════════════════════════════════════════════

/// Configuration for ETA service
class EtaConfig {
  final String clientId;
  final String clientSecret;
  final String registrationNumber;
  final String? activityCode;
  final String? branchId;

  /// `1.0` (الافتراضيّ — **توقيعُها إلزاميّ**) أو `0.9` (بنيةُ 1.0 نفسُها مع
  /// تعطيل التحقّق من التوقيع رسمياً، `/types/`): خيارٌ صريحٌ لتجارب **preprod**
  /// وحدَها، ويُرفَض على الإنتاج (`document_version_not_allowed_in_production`).
  final String documentVersion;

  /// `EGS` أو `GS1` فقط. **`GPC` مرفوضٌ** (الدليل: «Must be GS1 or EGS»).
  final String codingSystem;
  final bool isProduction;

  /// بياناتُ المُصدِر: الاسمُ والعنوانُ المنظَّم (من إعدادات الشركة).
  final String? issuerName;
  final EtaAddress? issuerAddress;

  const EtaConfig({
    required this.clientId,
    required this.clientSecret,
    required this.registrationNumber,
    this.activityCode,
    this.branchId,
    this.documentVersion = EtaDocumentBuilder.defaultVersion,
    this.codingSystem = 'EGS',
    this.isProduction = false,
    this.issuerName,
    this.issuerAddress,
  });

  /// مشكلةُ الإعداد قبل أيّ بناءٍ أو شبكة: `(رمز، رسالة)` أو `null` إن سلم.
  (String, String)? get configProblem {
    if (!EtaDocumentBuilder.supportedVersions.contains(documentVersion)) {
      return (
        'document_version_unsupported',
        'نسخةُ المستند «$documentVersion» غيرُ مدعومة (1.0 أو 0.9)',
      );
    }
    if (documentVersion == '0.9' && isProduction) {
      return (
        'document_version_not_allowed_in_production',
        'النسخة 0.9 (بلا تحقّقٍ من التوقيع) لتجارب preprod وحدَها — الإنتاجُ 1.0 موقَّعة',
      );
    }
    if (!EtaDocumentBuilder.allowedItemTypes.contains(codingSystem)) {
      return (
        'unsupported_item_type',
        'نظامُ الترميز «$codingSystem» مرفوضٌ — GS1 أو EGS فقط',
      );
    }
    return null;
  }

  /// Identity server URL
  String get identityUrl => isProduction
      ? 'https://id.eta.gov.eg/connect/token'
      : 'https://id.preprod.eta.gov.eg/connect/token';

  /// API base URL
  String get apiBaseUrl => isProduction
      ? 'https://api.invoicing.eta.gov.eg/api/v1'
      : 'https://api.preprod.invoicing.eta.gov.eg/api/v1';
}

/// OAuth2 token with expiry tracking
class EtaToken {
  final String accessToken;
  final DateTime expiresAt;

  EtaToken({required this.accessToken, required this.expiresAt});

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Result from ETA document submission
class EtaSubmissionResult {
  final bool success;
  final String? submissionId;
  final List<EtaDocumentResult> acceptedDocuments;
  final List<EtaDocumentResult> rejectedDocuments;
  final String? errorMessage;
  final String? rawResponse;

  /// رمزٌ ثابتٌ لفشلٍ **قبل الشبكة** (`signer_not_configured` · `signing_failed`
  /// · `unsupported_item_type` · `issuer_address_incomplete` ...). `null` لما سواه.
  final String? errorCode;

  EtaSubmissionResult({
    required this.success,
    this.submissionId,
    this.acceptedDocuments = const [],
    this.rejectedDocuments = const [],
    this.errorMessage,
    this.rawResponse,
    this.errorCode,
  });
}

/// Individual document result within a submission
class EtaDocumentResult {
  final String internalId;
  final String? uuid;
  final String? longId;
  final String? hashKey;

  /// سببُ الرفض (`code: message (target)` + تفاصيلُه) للمرفوض.
  final String? errorMessage;

  EtaDocumentResult({
    required this.internalId,
    this.uuid,
    this.longId,
    this.hashKey,
    this.errorMessage,
  });
}

/// هل [raw] هي الحالةُ [expected] **بلا حساسيةٍ لحالة الأحرف**؟
/// (`Valid` = `valid` = ` VALID `) — البوّابةُ تردّ بالأحرف الصغيرة.
bool etaStatusIs(Object? raw, String expected) =>
    raw is String && raw.trim().toLowerCase() == expected.toLowerCase();

/// Document validation status from ETA
class EtaDocumentStatus {
  final String status; // 'Valid', 'Invalid', 'Rejected', 'Cancelled'
  final String? validationStepStatus;
  final List<Map<String, dynamic>> validationErrors;

  EtaDocumentStatus({
    required this.status,
    this.validationStepStatus,
    this.validationErrors = const [],
  });
}

/// ETA Egypt E-Invoicing Service
///
/// Handles OAuth2 authentication, document submission (V0.9/V1.0),
/// status polling, and cancellation for the Egyptian Tax Authority.
class EtaService {
  final EtaConfig config;
  final http.Client _httpClient;
  EtaToken? _cachedToken;

  /// مُوقِّعُ المُصدِر. `null` = **لا مُوقِّع**: مستندُ 1.0 لا يُرسَل أبداً
  /// (`signer_not_configured`) ولا يُزيَّف توقيع. التنفيذُ الحقيقيُّ (CAdES-BES
  /// على USB token) الدفعةُ ب.
  final EtaSigner? signer;
  static const EtaDocumentBuilder _builder = EtaDocumentBuilder();

  final bool allowNetwork;
  final Future<bool> Function()? networkGate;

  EtaService({required this.config, http.Client? httpClient, this.signer,
    this.allowNetwork = false, this.networkGate})
    : _httpClient = EInvoiceSafeClient(httpClient ?? http.Client(), config.clientSecret);

  Future<void> _guardNetwork() async {
    if (!allowNetwork && !(await networkGate?.call() ?? false)) {
      throw const EInvoiceTransmissionBlocked();
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // AUTHENTICATION — المصادقة (OAuth2 Client Credentials)
  // ─────────────────────────────────────────────────────────────────────────

  /// Get a valid access token (with caching)
  Future<String> getAccessToken() async {
    await _guardNetwork();
    if (_cachedToken != null && !_cachedToken!.isExpired) {
      return _cachedToken!.accessToken;
    }

    await _guardNetwork();
    final response = await _httpClient.post(
      Uri.parse(config.identityUrl),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'client_credentials',
        'client_id': config.clientId,
        'client_secret': config.clientSecret,
        'scope': 'InvoicingAPI',
      },
    );

    if (response.statusCode != 200) {
      throw EtaAuthException(
        'فشل المصادقة مع ETA: ${response.statusCode}',
        response.body,
      );
    }

    final data = json.decode(response.body);
    final expiresIn = data['expires_in'] as int? ?? 3600;
    _cachedToken = EtaToken(
      accessToken: data['access_token'] as String,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn - 60)),
    );

    return _cachedToken!.accessToken;
  }

  /// Test connection to ETA servers
  Future<bool> testConnection() async {
    await _guardNetwork();
    try {
      await getAccessToken();
      return true;
    } on EInvoiceTransmissionBlocked {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DOCUMENT SUBMISSION — إرسال المستندات
  // ─────────────────────────────────────────────────────────────────────────

  /// Submit a single invoice to ETA
  Future<EtaSubmissionResult> submitInvoice(
    Map<String, dynamic> invoicePayload,
  ) async {
    return submitDocuments([invoicePayload]);
  }

  /// Submit batch of documents (up to 200 per batch per ETA specs)
  /// Includes auto-retry with exponential backoff (up to 3 attempts)
  Future<EtaSubmissionResult> submitDocuments(
    List<Map<String, dynamic>> documents,
  ) async {
    await _guardNetwork();
    if (documents.isEmpty) {
      return EtaSubmissionResult(
        success: false,
        errorMessage: 'لا توجد مستندات للإرسال',
      );
    }

    // البناءُ والتوقيعُ **قبل المصادقة والشبكة**: فشلٌ صريحٌ برمزٍ ثابت، ولا
    // طلبَ يخرج لمستندٍ ناقصٍ أو غيرِ موقَّع.
    final String body;
    try {
      body = await _prepareBody(documents);
    } on EtaBuildException catch (e) {
      return _failBeforeNetwork(e.code, e.message);
    } on EtaSigningException catch (e) {
      return _failBeforeNetwork(e.code, e.message);
    }

    final token = await getAccessToken();
    final url = '${config.apiBaseUrl}/documentsubmissions'; // Corrected URL

    // Retry with exponential backoff (3 attempts)
    const maxRetries = 3;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        await _guardNetwork();
        final response = await _httpClient.post( // Changed _client to _httpClient
          Uri.parse(url),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
            'Content-Length': utf8.encode(body).length.toString(),
          },
          body: body,
        );

        if (response.statusCode == 202 || response.statusCode == 200) {
          final parsed = EtaSubmissionResponse.fromJson(
              jsonDecode(response.body) as Map<String, dynamic>);
          final acceptedDocs = [
            for (final d in parsed.accepted)
              EtaDocumentResult(
                uuid: d.uuid,
                longId: d.longId,
                internalId: d.internalId,
                hashKey: d.hashKey,
              ),
          ];
          final rejectedDocs = [
            for (final d in parsed.rejected)
              EtaDocumentResult(
                  internalId: d.internalId, errorMessage: d.reason),
          ];

          return EtaSubmissionResult(
            success: rejectedDocs.isEmpty,
            submissionId: parsed.submissionUuid,
            acceptedDocuments: acceptedDocs,
            rejectedDocuments: rejectedDocs,
            errorMessage:
                rejectedDocs.isEmpty ? null : parsed.rejectionSummary,
            rawResponse: response.body, // Added rawResponse
          );
        }

        // If it's a server error (5xx), retry
        if (response.statusCode >= 500 && attempt < maxRetries) {
          await Future.delayed(Duration(seconds: attempt * 2)); // backoff
          continue;
        }

        // Auth errors — don't retry
        if (response.statusCode == 401) {
          _cachedToken = null; // Force re-auth
          throw EtaAuthException('انتهت صلاحية التوكن');
        }

        return EtaSubmissionResult(
          success: false,
          errorMessage: 'خطأ ETA ${response.statusCode}: ${response.body}',
          rawResponse: response.body, // Added rawResponse
        );
      } catch (e) {
        if (e is EtaAuthException || e is EInvoiceTransmissionBlocked) rethrow;
        if (attempt == maxRetries) {
          return EtaSubmissionResult(
            success: false,
            errorMessage: 'فشل الإرسال بعد $maxRetries محاولات: $e',
          );
        }
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }

    return EtaSubmissionResult(
      success: false,
      errorMessage: 'فشل الإرسال — استنفدت المحاولات',
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STATUS POLLING — متابعة حالة المستند
  // ─────────────────────────────────────────────────────────────────────────

  /// Check submission status by submission ID
  Future<EtaDocumentStatus> checkSubmissionStatus(String submissionId) async {
    final token = await getAccessToken();

    await _guardNetwork();
    final response = await _httpClient.get(
      Uri.parse('${config.apiBaseUrl}/documentsubmissions/$submissionId'),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw EtaApiException('فشل استعلام حالة المستند', response.body);
    }

    final data = json.decode(response.body);
    return EtaDocumentStatus(
      status: data['overallStatus'] as String? ?? 'Unknown',
      validationStepStatus: data['validationStepStatus'] as String?,
    );
  }

  /// Check document status by UUID (more detailed)
  Future<EtaDocumentStatus> checkDocumentStatus(String documentUuid) async {
    final token = await getAccessToken();

    await _guardNetwork();
    final response = await _httpClient.get(
      Uri.parse('${config.apiBaseUrl}/documents/$documentUuid/raw'),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw EtaApiException('فشل استعلام المستند', response.body);
    }

    final data = json.decode(response.body);
    final errors = <Map<String, dynamic>>[];

    if (data['validationResults'] != null) {
      for (final step
          in (data['validationResults']['validationSteps'] as List? ?? [])) {
        // البوّابةُ تردّ `valid`/`invalid` بحروفٍ صغيرة (Get Document Details)
        // وكودُنا القديمُ يفترض `Valid` — فالمقارنةُ بلا حساسيةٍ لحالة الأحرف.
        if (!etaStatusIs(step['status'], 'valid')) {
          errors.add({
            'step': step['name'],
            'status': step['status'],
            'error': step['error'],
          });
        }
      }
    }

    return EtaDocumentStatus(
      status: data['status'] as String? ?? 'Unknown',
      validationErrors: errors,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // CANCELLATION — إلغاء الفاتورة (خلال 72 ساعة)
  // ─────────────────────────────────────────────────────────────────────────

  /// Cancel a document (within 72-hour grace period)
  Future<bool> cancelDocument(String documentUuid, String reason) async {
    final token = await getAccessToken();

    await _guardNetwork();
    final response = await _httpClient.put(
      Uri.parse('${config.apiBaseUrl}/documents/state/$documentUuid/state'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: json.encode({'status': 'cancelled', 'reason': reason}),
    );

    return response.statusCode == 200;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DOCUMENT BUILDING — بناء المستند بصيغة ETA
  // ─────────────────────────────────────────────────────────────────────────

  /// الحمولةُ الداخليّةُ ⇒ مستنداتٌ رسميّةٌ (v1.0 موقَّعةً) ⇒ جسمُ الإرسال.
  ///
  /// النصُّ الذي يُوقَّع هو **النصُّ نفسُه الذي يُرسَل** (شجرةٌ واحدةٌ تُسلسَل
  /// وتُكتب)، فلا إعادةَ ترميزٍ بينهما تُبطل التوقيع.
  Future<String> _prepareBody(List<Map<String, dynamic>> documents) async {
    final problem = config.configProblem;
    if (problem != null) throw EtaBuildException(problem.$1, problem.$2);

    final setup = EtaIssuerSetup(
      registrationNumber: config.registrationNumber,
      version: config.documentVersion,
      name: config.issuerName,
      address: config.issuerAddress,
      branchId: config.branchId,
      activityCode: config.activityCode,
    );
    final prepared = <Map<String, Object?>>[];
    for (final doc in documents) {
      final built = _builder.build(etaInputFromPayload(doc, setup));
      // 0.9: التحقّقُ من التوقيع معطَّلٌ رسميّاً (preprod فقط). 1.0: توقيعٌ أو فشل.
      prepared.add(config.documentVersion == '1.0'
          ? await signEtaDocument(built.document, signer)
          : built.document);
    }
    return encodeEtaSubmissionBody(prepared);
  }

  EtaSubmissionResult _failBeforeNetwork(String code, String message) =>
      EtaSubmissionResult(
        success: false,
        errorCode: code,
        errorMessage: '$code: $message',
      );

  // ─────────────────────────────────────────────────────────────────────────
  // QR CODE — رمز الاستجابة السريعة
  // ─────────────────────────────────────────────────────────────────────────

  /// Generate QR code content for ETA receipt
  /// Uses the UUID + long ID format returned from submission
  static String generateQrContent({
    required String uuid,
    required String longId,
  }) {
    // ETA QR code typically contains the document URL
    return 'https://invoicing.eta.gov.eg/documents/$uuid/share/$longId';
  }

  /// Dispose HTTP client
  void dispose() => _httpClient.close();
}

// ═══════════════════════════════════════════════════════════════════════════
// EXCEPTIONS
// ═══════════════════════════════════════════════════════════════════════════

class EtaAuthException implements Exception {
  final String message;
  final String? details;
  EtaAuthException(this.message, [this.details]);
  @override
  String toString() =>
      'EtaAuthException: $message${details != null ? ' ($details)' : ''}';
}

class EtaApiException implements Exception {
  final String message;
  final String? details;
  EtaApiException(this.message, [this.details]);
  @override
  String toString() =>
      'EtaApiException: $message${details != null ? ' ($details)' : ''}';
}