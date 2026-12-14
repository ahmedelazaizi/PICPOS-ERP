/// PicPos assistant knowledge base (model, loader and the engine contract),
/// plus the local retrieval engine and the golden evaluation (batch D-3).
library;

export 'src/answer_decision.dart';
export 'src/arabic_text.dart';
export 'src/confidence_policy.dart';
export 'src/deep_link.dart' show kKeyboardNote;
export 'src/dialect_lexicon.dart';
export 'src/engine_api.dart';
export 'src/fake_engine.dart';
export 'src/golden_eval.dart';
export 'src/kb_card.dart';
export 'src/kb_index.dart';
export 'src/kb_signoff.dart';
export 'src/keyboard_layout.dart';
export 'src/local_retrieval_engine.dart';
export 'src/query_params.dart';
export 'src/query_params_tables.dart' show kCashCustomerName;
export 'src/sha256.dart';
