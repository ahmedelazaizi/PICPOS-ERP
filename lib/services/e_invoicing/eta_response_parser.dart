// قراءةُ استجابة `POST /api/v1/documentsubmissions` — خالصةٌ بلا شبكة.
//
// الشكلُ الرسميّ (https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/):
//   submissionUUID · acceptedDocuments[{uuid,longId,internalId}] ·
//   rejectedDocuments[{internalId, error{code,message,target,details[]}}]
//
// ‏`submissionId` (المفتاحُ القديمُ في كودنا) يبقى **مقبولاً للقراءة فقط** إن
// وُجد (بياناتٌ سابقةٌ أو مُحاكٍ قديم)، و`submissionUUID` يغلبه دائماً.
library;

/// مستندٌ مقبول.
class EtaAcceptedDoc {
  const EtaAcceptedDoc({
    required this.internalId,
    required this.uuid,
    this.longId,
    this.hashKey,
  });

  final String internalId;
  final String uuid;
  final String? longId;
  final String? hashKey;
}

/// مستندٌ مرفوضٌ بسببه.
class EtaRejectedDoc {
  const EtaRejectedDoc({required this.internalId, required this.reason});

  final String internalId;

  /// سببٌ مقروءٌ: `code: message (target)` ثمّ تفاصيلُ `details` سطراً سطراً.
  final String reason;
}

/// الاستجابةُ كلُّها.
class EtaSubmissionResponse {
  const EtaSubmissionResponse({
    required this.submissionUuid,
    required this.accepted,
    required this.rejected,
  });

  final String? submissionUuid;
  final List<EtaAcceptedDoc> accepted;
  final List<EtaRejectedDoc> rejected;

  /// أسبابُ الرفض كلُّها نصّاً واحداً (للسجلّ والواجهة).
  String get rejectionSummary => rejected
      .map((r) => r.reason.isEmpty
          ? r.internalId
          : '${r.internalId}: ${r.reason}')
      .join(' | ');

  factory EtaSubmissionResponse.fromJson(Map<String, dynamic> data) {
    String? text(Object? v) {
      if (v == null) return null;
      final s = '$v'.trim();
      return s.isEmpty ? null : s;
    }

    final accepted = <EtaAcceptedDoc>[
      for (final d in (data['acceptedDocuments'] as List? ?? const []))
        if (d is Map)
          EtaAcceptedDoc(
            internalId: text(d['internalId']) ?? '',
            uuid: text(d['uuid']) ?? '',
            longId: text(d['longId']),
            hashKey: text(d['hashKey']),
          ),
    ];
    final rejected = <EtaRejectedDoc>[
      for (final d in (data['rejectedDocuments'] as List? ?? const []))
        if (d is Map)
          EtaRejectedDoc(
            internalId: text(d['internalId']) ?? '',
            reason: _errorText(d['error']),
          ),
    ];
    return EtaSubmissionResponse(
      submissionUuid: text(data['submissionUUID']) ?? text(data['submissionId']),
      accepted: accepted,
      rejected: rejected,
    );
  }

  /// `error` كائنٌ رسميّ، أو نصٌّ (مُحاكٍ قديم)، أو غائب.
  static String _errorText(Object? e) {
    if (e == null) return '';
    if (e is! Map) return '$e';
    final code = '${e['code'] ?? ''}'.trim();
    final message = '${e['message'] ?? ''}'.trim();
    final target = '${e['target'] ?? ''}'.trim();
    final head = [
      if (code.isNotEmpty) code,
      if (message.isNotEmpty) message,
    ].join(': ');
    final withTarget = target.isEmpty ? head : '$head ($target)';
    final details = <String>[
      for (final d in (e['details'] as List? ?? const []))
        if (_errorText(d).isNotEmpty) _errorText(d),
    ];
    return [withTarget, ...details].where((s) => s.isNotEmpty).join(' · ');
  }
}
