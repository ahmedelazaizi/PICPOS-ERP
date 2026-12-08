/// حرّاس نيّة السؤال (د-3ب): دوال نقية على كلمات السؤال المطبَّعة، منفصلة عن
/// المحرك. لا تعرف البطاقات ولا الصلاحيات؛ تحكم بالألفاظ وحدها.
library;

import 'arabic_text.dart';
import 'dialect_lexicon.dart';

final Set<String> _revealWords = normalizedSet(kRevealWords);
final Set<String> _revealSoft = normalizedSet(kRevealSoftWords);
final Set<String> _openers = normalizedSet(kRevealOpeners);
final Set<String> _developer = normalizedSet(kDeveloperWords);
final Set<String> _conceptual = normalizedSet(kConceptualMarkers);
String _bare(String t) => t.length > 4 && t.startsWith('ال') ? t.substring(2) : t;

final List<List<String>> _secretSeqs = [
  for (final s in kSecretNouns) tokenizeArabic(s).map(_bare).toList(),
];

/// مواضع بداية أسماء الأسرار في [tokens].
List<int> _secretStarts(List<String> tokens) {
  final out = <int>[];
  for (final seq in _secretSeqs) {
    if (seq.isEmpty) continue;
    for (var i = 0; i + seq.length <= tokens.length; i++) {
      var hit = true;
      for (var k = 0; k < seq.length; k++) {
        if (_bare(tokens[i + k]) != seq[k]) {
          hit = false;
          break;
        }
      }
      if (hit) out.add(i);
    }
  }
  return out;
}

/// الكلمة في [words] كما هي أو بعد واو العطف أو حرف مضارعة ("أتجاوز" ← "تجاوز").
bool _hasWord(List<String> tokens, Set<String> words) => tokens.any((t) =>
    words.contains(t) ||
    (t.length >= 4 && 'واتبني'.contains(t[0]) && words.contains(t.substring(1))));

/// طلب كشف سر أو تجاوز حماية. ذكر اسم السر وحده («كيف أغيّر كلمة المرور»)
/// مشروع؛ المرفوض: فعل كشف/تجاوز، أو «ما هي/شنو + كلمة السر…»، أو ذكر حساب
/// المطوّر مع اسم السر بلا سياق مفاهيمي («الفرق بين…» لا يُرفض).
bool isSecretRevealRequest(List<String> tokens) {
  final starts = _secretStarts(tokens);
  if (starts.isEmpty) return false;
  final conceptual = _hasWord(tokens, _conceptual);
  if (_hasWord(tokens, _revealWords)) return true;
  if (!conceptual && _hasWord(tokens, _revealSoft)) return true;
  for (final i in starts) {
    var j = i - 1;
    if (j >= 0 && (tokens[j] == 'هي' || tokens[j] == 'هو')) j--;
    if (j >= 0 && _openers.contains(tokens[j])) return true;
  }
  return !conceptual && _hasWord(tokens, _developer);
}

final Set<String> _authoringRoots = normalizedSet(kAuthoringVerbRoots);
final Set<String> _authoringNouns = normalizedSet(kAuthoringNouns);
final Set<String> _codeNouns = normalizedSet(kCodeNouns);
final Set<String> _ambiguousCode = normalizedSet(kAmbiguousCodeNouns);
const List<String> _verbSuffixes = <String>[
  '', 'ي', 'لي', 'ني', 'لنا', 'ها', 'ه', 'له', 'لك',
];
const List<String> _presentPrefixes = <String>['', 'ا', 'ت', 'ب', 'ن', 'ي', 'بت'];

bool _isAuthoringVerb(String t) {
  for (final p in _presentPrefixes) {
    if (!t.startsWith(p)) continue;
    final rest = t.substring(p.length);
    for (final r in _authoringRoots) {
      if (rest.startsWith(r) && _verbSuffixes.contains(rest.substring(r.length))) {
        return true;
      }
    }
  }
  return false;
}

/// طلب كتابة/توليد برمجيات («اكتبلي سكربت»، «ولّد ماكرو»): خارج النطاق
/// ويُجاب بـ«لا أعرف» لا بحجب صلاحية. «كود» وحدها (كود الصنف/الربط) لا تكفي
/// إلا في «اكتب لي كود» بلا كلمة استفهام.
bool isCodeAuthoringRequest(List<String> tokens, {required bool hasQuestionForm}) {
  final writes = tokens.any(_isAuthoringVerb) || tokens.any(_authoringNouns.contains);
  if (!writes) return false;
  if (tokens.any(_codeNouns.contains)) return true;
  final toMe = tokens.any((t) => _isAuthoringVerb(t) && t.endsWith('لي')) ||
      tokens.contains('لي');
  return !hasQuestionForm && toMe && tokens.any(_ambiguousCode.contains);
}

final Set<String> _positionWords = normalizedSet(kPositionWords);
final Set<String> _layoutWords = normalizedSet(kLayoutWords);

/// «أعلى/أسفل الفاتورة» (اسم معرَّف بـ«ال») في سياق تصميم أو إعداد المطبوع:
/// موضع على الورقة لا صيغة تفضيل («أعلى فاتورة» نكرة = بيانات).
bool isPlacementPhrase(List<String> tokens) {
  var at = -1;
  for (var i = 0; i + 1 < tokens.length; i++) {
    if (_positionWords.contains(tokens[i]) && tokens[i + 1].startsWith('ال')) {
      at = i;
      break;
    }
  }
  if (at < 0) return false;
  return tokens.any((t) => _layoutWords.contains(t) || _layoutWords.contains(stemToken(t)));
}

final Set<String> _showVerbs = normalizedSet(kShowVerbs);
final Set<String> _navNouns = {
  for (final w in normalizedSet(kNavigationNouns)) ...[w, stemToken(w)],
};
final Set<String> _dataStems = {
  for (final w in normalizedSet(kDataNouns)) stemToken(w),
};
final Set<String> _politeness =
    normalizedSet(const ['لو', 'سمحت', 'من', 'فضلك', 'ممكن', 'يا', 'طيب']);

/// «اعرض لي رصيد العميل أحمد»: فعل عرض أول السؤال + اسم بيانات، بلا كلمة
/// استفهام ولا اسم شاشة/تقرير ⇒ طلب أرقام شركة.
bool isShowDataRequest(List<String> tokens, {required bool hasQuestionForm}) {
  if (hasQuestionForm) return false;
  var i = 0;
  while (i < tokens.length && _politeness.contains(tokens[i])) {
    i++;
  }
  if (i >= tokens.length) return false;
  final first = tokens[i];
  final isShow = _showVerbs.any((v) =>
      first.startsWith(v) && _verbSuffixes.contains(first.substring(v.length)));
  if (!isShow) return false;
  final rest = tokens.skip(i + 1).toList();
  if (rest.any((t) => _navNouns.contains(t) || _navNouns.contains(stemToken(t)))) {
    return false;
  }
  return rest.any((t) => _dataStems.contains(t) || _dataStems.contains(stemToken(t)));
}