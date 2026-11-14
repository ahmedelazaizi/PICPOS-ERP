# حالة الأتمتة = العمود الأخير في scenario_catalog.md (كما في coverage_calc.py) + طبقة
# «qa_e2e»: كل معرّف سيناريو يظهر بين أقواس في اسم test/group داخل test/qa_e2e/*.dart
# ولو في حالة واحدة غير متخطّاة يُحتسب «مغطى (qa_e2e)»؛ وإن كانت كل حالاته skip بعيب
# فهو «محجوب بعيب». لا يحرّر scenario_catalog.md ولا يشغّل اختبارات.
#   python tool/qa/coverage_p0.py [--out PATH]
import collections
import glob
import io
import re
import sys

ROOT = r'D:\PICPOS-ERP'
SRC = ROOT + r'\.agents\qa\scenario_catalog.md'
OUT = ROOT + r'\.agents\qa\evidence\catalog_coverage_after_p0c.md'
if '--out' in sys.argv:
    OUT = sys.argv[sys.argv.index('--out') + 1]

rows = []
for l in open(SRC, encoding='utf-8'):
    if not l.startswith('|'):
        continue
    c = [x.strip() for x in l.strip().strip('|').split('|')]
    if len(c) >= 6 and re.match(r'^[A-Z]+-\d{3}$', c[0]):
        rows.append((c[0], c[1], c[-1]))


def catalogue_status(a):
    s = a.strip('* ')
    if s.upper().startswith('GAP'):
        return 'GAP'
    if s.startswith('جزئي') or 'جزئي' in a[:12]:
        return 'partial'
    if 'GAP' in a.upper() and 'test/' not in a:
        return 'GAP'
    return 'covered' if ('test/' in a or '.dart' in a) else 'other'


# ── طبقة qa_e2e ──
active, skipped = set(), set()
id_re = re.compile(r'\[([A-Z]{2,4}-\d{3}[a-z]?)\]')
for f in glob.glob(ROOT + r'\test\qa_e2e\*_test.dart'):
    lines = io.open(f, encoding='utf-8').read().split('\n')
    for i, ln in enumerate(lines):
        if not re.search(r"\b(test|testWidgets|group)\(", ln) and "'[" not in ln:
            continue
        ids = {m.group(1)[:7] for m in id_re.finditer(ln) if not m.group(1).startswith('DEFECT')}
        if not ids:
            continue
        window = '\n'.join(lines[i:i + 3])
        (skipped if re.search(r"skip:\s*'DEFECT", window) else active).update(ids)


def effective(i, a):
    if i in active:
        return 'qa_e2e'
    if i in skipped:
        return 'defect'
    return catalogue_status(a)


def table(use_layer):
    cnt = collections.OrderedDict()
    for i, p, a in rows:
        sec = i.split('-')[0]
        st = effective(i, a) if use_layer else catalogue_status(a)
        d = cnt.setdefault(sec, collections.Counter())
        d['n'] += 1
        d[st] += 1
        if p == 'P0':
            d['p0'] += 1
            d['p0_' + st] += 1
    return cnt


before, after = table(False), table(True)


def tot(cnt, key, skip=()):
    return sum(d[key] for s, d in cnt.items() if s not in skip)


out = ['# تغطية السيناريوهات P0 — قبل/بعد P0-C (محسوبة: tool/qa/coverage_p0.py)', '',
       'القاعدة: **قبل** = عمود «الآلي» في scenario_catalog.md كما هو (coverage_calc.py). '
       '**بعد** = القاعدة نفسها + طبقة `qa_e2e`: معرّف يظهر `[XXX-000]` في اسم test/group داخل '
       '`test/qa_e2e/*.dart` ولو في حالة واحدة غير متخطّاة = «مغطى (qa_e2e)»؛ وإن كانت كل حالاته '
       '`skip: DEFECT-…` = «محجوب بعيب». «مغطى» تعني وجود اختبار يؤكد أثراً حقيقياً — لا تعني أنه يغطي كل الأوضاع.', '',
       '| القسم | سيناريوهات | P0 | P0 مغطى (قبل) | P0 جزئي (قبل) | P0 GAP (قبل) | P0 مغطى بعد (كتالوج+qa_e2e) | منها qa_e2e | P0 محجوب بعيب | P0 جزئي بعد | P0 GAP بعد |',
       '|---|---|---|---|---|---|---|---|---|---|---|']
for s in after:
    b, a = before[s], after[s]
    out.append('| %s | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d |' % (
        s, a['n'], a['p0'], b['p0_covered'], b['p0_partial'], b['p0_GAP'],
        a['p0_covered'] + a['p0_qa_e2e'], a['p0_qa_e2e'], a['p0_defect'], a['p0_partial'], a['p0_GAP']))
out.append('| **المجموع** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** |' % (
    tot(after, 'n'), tot(after, 'p0'), tot(before, 'p0_covered'), tot(before, 'p0_partial'), tot(before, 'p0_GAP'),
    tot(after, 'p0_covered') + tot(after, 'p0_qa_e2e'), tot(after, 'p0_qa_e2e'), tot(after, 'p0_defect'),
    tot(after, 'p0_partial'), tot(after, 'p0_GAP')))
sk = ('INT',)
out += ['', '**ملخص P0 (أقسام بلا INT — مطابق لأرقام coverage_calc.py)**: قبل مغطى %d / جزئي %d / GAP %d من %d؛ بعد مغطى %d / جزئي %d / GAP %d.' % (
    tot(before, 'p0_covered', sk), tot(before, 'p0_partial', sk), tot(before, 'p0_GAP', sk), tot(before, 'p0', sk),
    tot(after, 'p0_covered', sk) + tot(after, 'p0_qa_e2e', sk), tot(after, 'p0_partial', sk), tot(after, 'p0_GAP', sk)),
    '', '**مع INT**: قبل مغطى %d / جزئي %d / GAP %d من %d؛ بعد مغطى %d / جزئي %d / GAP %d.' % (
    tot(before, 'p0_covered'), tot(before, 'p0_partial'), tot(before, 'p0_GAP'), tot(before, 'p0'),
    tot(after, 'p0_covered') + tot(after, 'p0_qa_e2e'), tot(after, 'p0_partial'), tot(after, 'p0_GAP'))]
out += ['', '## P0 غير المغطّى بعد (partial/GAP)'
, '', '| المعرّف | الحالة | الآلي (من الكتالوج) |', '|---|---|---|']
for i, p, a in rows:
    if p == 'P0' and effective(i, a) in ('partial', 'GAP', 'other'):
        out.append('| %s | %s | %s |' % (i, effective(i, a), a.replace('|', '/')[:150]))
out += ['', '## P0 فيها حالة محجوبة بعيب مفتوح (skip: DEFECT-…) — الحالات الأخرى للمعرّف فعّالة', '']
for i, p, a in rows:
    if p == 'P0' and i in skipped:
        out.append('- ' + i)
p1 = [(i, a) for i, p, a in rows if p == 'P1']
p1_cat = sum(1 for i, a in p1 if catalogue_status(a) == 'covered')
p1_qa = sorted(i for i, a in p1 if i in active)
p1_qa_new = [i for i in p1_qa if catalogue_status(dict(p1)[i]) != 'covered']
p1_left = sorted(i for i, a in p1 if effective(i, a) in ('partial', 'GAP', 'other'))
out += ['', '## P1', '',
        '- إجمالي P1 في الكتالوج: %d؛ مغطى بالكتالوج (قبل): %d؛ فعّال في qa_e2e: %d (منها %d كانت partial/GAP في الكتالوج)؛ المتبقي partial/GAP: %d.' % (
            len(p1), p1_cat, len(p1_qa), len(p1_qa_new), len(p1_left)),
        '- P1 مغطّاة حديثاً بـqa_e2e: ' + ', '.join(p1_qa_new),
        '- P1 متبقية (partial/GAP): ' + ', '.join(p1_left), '']
out += ['', '## معرّفات qa_e2e الفعّالة', '', ', '.join(sorted(active)), '']
io.open(OUT, 'w', encoding='utf-8').write('\n'.join(out))
sys.stdout.reconfigure(encoding='utf-8')
print('\n'.join(out))
