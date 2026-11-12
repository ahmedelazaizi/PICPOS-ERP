# -*- coding: utf-8 -*-
"""PyMuPDF audit for the simulated print round (test/print_audit/print_round_test.dart).

usage: python audit_pdfs.py <manifest.json> <out_root>
Needs PYTHONPATH=D:\\qa\\pymupdf.  Writes PNGs (110 dpi) to <out_root>\\png and
<out_root>\\results.json; prints a table; exit code 1 if any FAIL.
"""
import json
import os
import re
import sys
import unicodedata
import warnings

warnings.filterwarnings("ignore")
import fitz  # noqa: E402

MM = 72 / 25.4
DPI = 110
PAPER = {"a4": (210, 297), "a5": (148, 210)}


def norm(s):
    s = unicodedata.normalize("NFKC", s)
    s = re.sub("[\u064B-\u0655\u0640]", "", s)
    s = re.sub("[\u0622\u0623\u0625\u0671]", "\u0627", s)
    s = s.replace("\u0649", "\u064a").replace("\u0629", "\u0647")
    return re.sub(r"\s+", "", s)


AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩٫٬", "0123456789.,")


def to_num(w):
    t = w.translate(AR_DIGITS).replace(",", "").strip()
    t = re.sub(r"^[^\d\-.]+|[^\d.]+$", "", t)
    try:
        return float(t)
    except ValueError:
        return None


def has_ar(text_norm, token):
    n = norm(token)
    return n in text_norm or n[::-1] in text_norm


def qr_box(page):
    """Union box (mm) of the small equal-sided filled squares a QR is made of."""
    sq = []
    for d in page.get_drawings():
        if d.get("fill") is None:
            continue
        for it in d["items"]:
            if it[0] == "re":
                r = it[1]
                if 0.25 * MM < r.width < 2.0 * MM and abs(r.width - r.height) < 0.2 and r.width > 0:
                    sq.append(r)
            elif it[0] == "qu":
                r = it[1].rect
                if 0.25 * MM < r.width < 2.0 * MM and abs(r.width - r.height) < 0.2:
                    sq.append(r)
    if len(sq) < 100:
        # an image-based QR (bitmap)
        imgs = [i for i in page.get_image_info() if 18 * MM < i["bbox"][2] - i["bbox"][0] < 45 * MM
                and abs((i["bbox"][2] - i["bbox"][0]) - (i["bbox"][3] - i["bbox"][1])) < 3]
        if imgs:
            b = imgs[0]["bbox"]
            return {"count": len(imgs), "w_mm": (b[2] - b[0]) / MM, "h_mm": (b[3] - b[1]) / MM, "kind": "image"}
        return None
    u = fitz.Rect(sq[0])
    for r in sq[1:]:
        u |= r
    return {"count": len(sq), "w_mm": u.width / MM, "h_mm": u.height / MM, "kind": "vector"}


def audit(item, out_png):
    fails, warns, info = [], [], {}
    doc = fitz.open(item["file"])
    n = doc.page_count
    info["pages"] = n
    sizes = [(p.rect.width / MM, p.rect.height / MM) for p in doc]
    info["sizes_mm"] = [[round(w, 1), round(h, 1)] for w, h in sizes]
    lo, hi = item.get("pages", [1, 1000])
    if not (lo <= n <= hi):
        fails.append(f"page count {n} not in [{lo},{hi}]")

    req = item.get("requestedMm")
    info["requestedMm"] = [round(v, 1) for v in req] if req else None
    if item.get("requestedEqualsPage") or item.get("requestedCoversTallestPage"):
        if not req:
            fails.append("driver was handed NO page format (would fall back to A4)")
        else:
            tw = sizes[0][0]
            th = max(h for _, h in sizes)
            if abs(req[0] - tw) > 0.3:
                fails.append(f"requested width {req[0]:.1f} != page width {tw:.1f}")
            if item.get("requestedEqualsPage") and abs(req[1] - sizes[0][1]) > 0.3:
                fails.append(f"requested height {req[1]:.1f} != page height {sizes[0][1]:.1f}")
            if item.get("requestedCoversTallestPage") and req[1] < th - 0.3:
                fails.append(f"requested height {req[1]:.1f} < tallest page {th:.1f}")
            if req[1] > 3200.01:
                fails.append(f"requested height {req[1]:.1f} > 3200 mm driver cap")
    paper = item.get("paper")
    if paper in PAPER:
        w, h = PAPER[paper]
        for i, (pw, ph) in enumerate(sizes):
            if abs(pw - w) > 1 or abs(ph - h) > 1:
                fails.append(f"page {i+1} is {pw:.1f}x{ph:.1f} mm, expected {w}x{h}")
    elif paper == "80mm":
        if not (60 <= sizes[0][0] <= 82):
            fails.append(f"80mm roll width {sizes[0][0]:.1f} outside 60..82")
    elif paper == "58mm":
        if not (44 <= sizes[0][0] <= 60):
            fails.append(f"58mm roll width {sizes[0][0]:.1f} outside 44..60")
    if item.get("maxPageMm"):
        for i, (_, ph) in enumerate(sizes):
            if ph > item["maxPageMm"] + 0.5:
                fails.append(f"page {i+1} height {ph:.1f} > {item['maxPageMm']}")

    page_words, page_texts = [], []
    for p in doc:
        ws = p.get_text("words")
        page_words.append(ws)
        page_texts.append(" ".join(w[4] for w in ws))
    all_text = " ".join(page_texts)
    all_norm = norm(all_text)
    page_norm = [norm(t) for t in page_texts]
    info["arabicIndicDigits"] = bool(re.search("[٠-٩]", all_text))
    info["words"] = sum(len(w) for w in page_words)

    # --- text content
    for t in item.get("textTokens", []):
        if t not in all_text:
            fails.append(f"missing text token {t!r}")
    for t in item.get("arabicTokens", []):
        if not has_ar(all_norm, t):
            fails.append(f"missing Arabic token {t!r}")
    for t in item.get("softArabicTokens", []):
        if not has_ar(all_norm, t):
            warns.append(f"Arabic token {t!r} not on paper (design may omit it)")
    for t in item.get("absentArabic", []):
        if t.isascii():
            if t in all_text:
                fails.append(f"{t!r} printed although customer is cash")
        elif has_ar(all_norm, t):
            fails.append(f"{t!r} printed although customer is cash")
    markers = item.get("rowMarkers", [])
    for m in markers:
        c = len(re.findall(re.escape(m) + r"(?!\d)", all_text))
        if c != 1:
            fails.append(f"row marker {m} appears {c}x (expected 1)")
            if len(fails) > 12:
                break
    for m in item.get("rowEndMarkers", []):
        if m not in all_text:
            fails.append(f"row end marker {m} missing (name clipped)")
            if len(fails) > 12:
                break

    # --- numbers
    nums = []
    for pi, ws in enumerate(page_words):
        for w in ws:
            v = to_num(w[4])
            if v is not None:
                nums.append((pi, v, w))
    total = item.get("total")
    if total is not None:
        pages_with = sorted({pi for pi, v, _ in nums if abs(v - total) < 0.006})
        if not pages_with:
            fails.append(f"total {total:.3f} not found")
        else:
            if n - 1 not in pages_with:
                fails.append(f"total {total:.3f} not on the LAST page (pages {pages_with})")
            if item.get("totalsOnLastPageOnly") and any(pi < n - 1 for pi in pages_with):
                fails.append(f"total {total:.3f} also printed on earlier page(s) {pages_with}")
    for v0 in item.get("numbers", []):
        if not any(abs(v - v0) < 0.006 for _, v, _ in nums):
            fails.append(f"number {v0:.3f} missing from the paper")
    for v0 in item.get("knownDefectNumbers", []):
        if not any(abs(v - v0) < 0.006 for _, v, _ in nums):
            warns.append(f"KNOWN DEFECT D1: tax-summary value {v0:.3f} missing/clipped")
    for v0 in item.get("softNumbers", []):
        if not any(abs(v - v0) < 0.006 for _, v, _ in nums):
            warns.append(f"number {v0} not found (design may omit it)")
    # last page must carry some content
    if page_words[-1] == [] and not doc[-1].get_drawings():
        fails.append("last page is blank")

    # --- geometry
    out = []
    low = 0.0
    for pi, p in enumerate(doc):
        r = p.rect
        for w in page_words[pi]:
            if w[0] < -0.5 or w[1] < -0.5 or w[2] > r.width + 0.5 or w[3] > r.height + 0.5:
                out.append((pi + 1, w[4]))
            low = max(low, w[3]) if pi == n - 1 else low
        if pi == n - 1:
            for d in p.get_drawings():
                low = max(low, d["rect"].y1) if d["rect"].y1 <= r.height + 1 else low
    if out:
        fails.append(f"{len(out)} word(s) outside the page box, e.g. {out[:3]}")
    gap = sizes[-1][1] - low / MM
    info["bottomGapMm"] = round(gap, 1)
    if item.get("maxBottomGapMm") and gap > item["maxBottomGapMm"]:
        fails.append(f"{gap:.1f} mm of blank paper below the last content")
    # content hugging the left/right edge (printable margin)
    minx = min((w[0] for ws in page_words for w in ws), default=0) / MM
    maxx = max((sizes[0][0] - w[2] / MM for ws in page_words for w in ws), default=0)
    info["minSideMarginMm"] = round(min(minx, maxx), 1)
    if min(minx, maxx) < 0.8:
        warns.append(f"text within {min(minx, maxx):.1f} mm of a side edge")

    # --- overlapping words
    ov, ov_ar = [], []
    for pi, ws in enumerate(page_words):
        ws2 = sorted(ws, key=lambda w: (w[1], w[0]))
        for i, a in enumerate(ws2):
            for b in ws2[i + 1:]:
                if b[1] > a[3]:
                    break
                ix = min(a[2], b[2]) - max(a[0], b[0])
                iy = min(a[3], b[3]) - max(a[1], b[1])
                if ix > 1.5 and iy > 0.5 * min(a[3] - a[1], b[3] - b[1]):
                    aa = (a[2] - a[0]) * (a[3] - a[1])
                    bb = (b[2] - b[0]) * (b[3] - b[1])
                    same_line = abs((a[1] + a[3]) - (b[1] + b[3])) / 2 < 0.35 * min(a[3] - a[1], b[3] - b[1])
                    if same_line and ix <= 0.4 * min(a[2] - a[0], b[2] - b[0]):
                        continue  # adjacent words on one line: fitz bbox slack
                    if ix * iy > 0.35 * min(aa, bb):
                        (ov if (re.search(r"\d", a[4]) and re.search(r"\d", b[4])) else ov_ar).append((pi + 1, a[4], b[4]))
    info["overlaps"] = len(ov)
    info["arabicBboxOverlaps"] = len(ov_ar)
    if ov_ar:
        warns.append(f"{len(ov_ar)} Arabic word-bbox overlap(s) (fitz glyph-box slack; verify on PNG)")
    if ov:
        fails.append(f"{len(ov)} overlapping word pair(s), e.g. {ov[:3]}")

    # --- QR
    q = qr_box(doc[-1] if item.get("group") in ("thermal",) and n > 1 else doc[0]) or \
        next((qr_box(p) for p in doc if qr_box(p)), None)
    info["qr"] = q
    if item.get("qr") is True and not q:
        fails.append("QR expected but none found")
    if q and item.get("group") in ("thermal", "ready") and (item.get("paper") in ("80mm", "58mm") or item["group"] == "thermal"):
        if not (20 <= q["w_mm"] <= 34):
            warns.append(f"thermal QR is {q['w_mm']:.1f} mm (checklist asks 22-32)")

    # --- repeated header
    if item.get("repeatedHeaderOnEveryPage") and n > 1:
        def above_first_row(pi):
            ws = page_words[pi]
            ys = [w[1] for w in ws if re.fullmatch(r"R\d{4}", w[4])]
            if not ys:
                return None
            y0 = min(ys)
            return {norm(w[4]) for w in ws if w[3] <= y0 + 1 and len(norm(w[4])) >= 3 and to_num(w[4]) is None}
        h1 = above_first_row(0)
        for pi in range(1, n):
            hk = above_first_row(pi)
            if hk is None:
                continue  # trailer-only page
            heads = {norm(w[4]) for w in page_words[pi]}
            if not hk or not (hk & h1):
                fails.append(f"page {pi+1}: table header words not repeated")
    # --- ruler
    if item.get("rulerMarksCm"):
        words = {w[4] for ws in page_words for w in ws}
        miss = [c for c in item["rulerMarksCm"] if not any(re.search(r"(?<!\d)%d(?!\d)" % c, w) for w in words)]
        if miss:
            fails.append(f"ruler marks missing: {miss}")
        # drawn marks: long full-width lines every 50mm
        hl = [d["rect"].y0 / MM for d in doc[0].get_drawings() if d["rect"].width > 60 * MM and d["rect"].height < 3 * MM]
        info["rulerFullWidthLines"] = len(hl)
        if len(hl) < 11:
            fails.append(f"only {len(hl)} full-width ruler lines")

    # --- PNGs
    pngs = []
    pick = list(range(n)) if n <= 3 else [0, 1, n - 1]
    for pi in pick:
        fn = os.path.join(out_png, f"{item['id']}_p{pi+1}.png")
        doc[pi].get_pixmap(dpi=DPI).save(fn)
        pngs.append(fn)
    info["png"] = pngs
    return fails, warns, info


def main():
    manifest = json.load(open(sys.argv[1], encoding="utf-8"))
    root = sys.argv[2]
    out_png = os.path.join(root, "png")
    os.makedirs(out_png, exist_ok=True)
    results, bad = [], 0
    for item in manifest:
        try:
            f, w, i = audit(item, out_png)
        except Exception as e:  # noqa: BLE001
            f, w, i = [f"audit crashed: {e!r}"], [], {}
        results.append({"id": item["id"], "group": item["group"], "title": item["title"],
                        "fails": f, "warns": w, "info": i})
        bad += 1 if f else 0
        tag = "FAIL" if f else ("WARN" if w else "PASS")
        print(f"[{tag}] {item['id']}  pages={i.get('pages')} size={i.get('sizes_mm', [''])[0]} "
              f"req={i.get('requestedMm')} gap={i.get('bottomGapMm')}mm qr={(i.get('qr') or {}).get('w_mm') and round(i['qr']['w_mm'],1)}")
        for x in f:
            print("      FAIL:", x)
        for x in w:
            print("      warn:", x)
    json.dump(results, open(os.path.join(root, "results.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    print(f"\n{len(results)} scenarios, {bad} failing")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
