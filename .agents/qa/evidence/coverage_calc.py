# يحسب حالة الأتمتة من scenario_catalog.md (العمود الأخير). لا يشغّل اختبارات.
import re,collections,sys
src=r'D:\PICPOS-ERP\.agents\qa\scenario_catalog.md'
rows=[]
for l in open(src,encoding='utf-8'):
    if not l.startswith('|'): continue
    c=[x.strip() for x in l.strip().strip('|').split('|')]
    if len(c)>=6 and re.match(r'^[A-Z]+-\d{3}$',c[0]):
        rows.append((c[0],c[1],c[-1]))
def st(a):
    s=a.strip('* ')
    if s.upper().startswith('GAP'): return 'GAP'
    if s.startswith('جزئي') or 'جزئي' in a[:12]: return 'partial'
    if 'GAP' in a.upper() and 'test/' not in a: return 'GAP'
    return 'covered' if ('test/' in a or '.dart' in a) else 'other'
cnt=collections.OrderedDict()
for i,p,a in rows:
    sec=i.split('-')[0]
    d=cnt.setdefault(sec,collections.Counter())
    d['n']+=1; d[st(a)]+=1
    if p=='P0': d['p0']+=1; d['p0_'+st(a)]+=1
out=['# مصفوفة التغطية الآلية — محسوبة من scenario_catalog.md','',
'المصدر: العمود الأخير «الآلي» في `.agents/qa/scenario_catalog.md` (أساسه HEAD da347c86). «مغطى» = يوجد ملف اختبار مذكور (لا يعني أنه كافٍ ولا أنه يغطي كل الأوضاع)؛ «جزئي» = مذكور صراحةً أنه جزئي؛ «GAP» = لا اختبار. الأرقام لا تعكس ملفات qa_e2e المضافة بعد هذا الأساس.','',
'| القسم | السيناريوهات | P0 | مغطى | جزئي | GAP | P0 مغطى | P0 جزئي | P0 GAP |','|---|---|---|---|---|---|---|---|---|']
T=collections.Counter()
for s,d in cnt.items():
    if s=='INT': continue
    out.append(f"| {s} | {d['n']} | {d['p0']} | {d['covered']} | {d['partial']} | {d['GAP']} | {d['p0_covered']} | {d['p0_partial']} | {d['p0_GAP']} |")
    T.update(d)
out.append(f"| **المجموع (أقسام)** | **{T['n']}** | **{T['p0']}** | **{T['covered']}** | **{T['partial']}** | **{T['GAP']}** | **{T['p0_covered']}** | **{T['p0_partial']}** | **{T['p0_GAP']}** |")
d=cnt['INT']
out.append(f"| INT (تكامل) | {d['n']} | {d['p0']} | {d['covered']} | {d['partial']} | {d['GAP']} | {d['p0_covered']} | {d['p0_partial']} | {d['p0_GAP']} |")
open('catalog_coverage_20261113.md','w',encoding='utf-8').write('\n'.join(out)+'\n')
print('\n'.join(out))
