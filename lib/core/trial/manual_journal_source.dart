// The desktop manual voucher uses these labels in reference_type. They are
// user-authored classifications, not provenance from a system document.
const manualJournalReferenceTypes = ['daily', 'adjustment', 'salary'];

// Reserved server-written provenance in the journal's unused idempotency slot.
// Never accepted from the public journal payload; classification stays intact.
const trialClientJournalMarker = 'trial:api_journals';
const trialManualGrandfatherSetting = 'trial_manual_journal_grandfather_id';
const trialJournalSourceIdentityCode = 'journal_source_identity_required';

bool isManualTrialJournal(bool isAutoPosted, String? referenceType) =>
    !isAutoPosted &&
    (referenceType == null ||
        manualJournalReferenceTypes.contains(referenceType));
