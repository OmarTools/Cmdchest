"""Translate README.md into the other project languages, keeping markdown/HTML intact."""
import re, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from translate import gtx, protect, restore

ROOT = Path(__file__).resolve().parent.parent
SRC = (ROOT / "README.md").read_text(encoding="utf-8")
LANGS = [("ar", "ar"), ("es", "es"), ("fr", "fr"), ("de", "de"), ("zh", "zh-CN"), ("hi", "hi"),
         ("pt", "pt"), ("ru", "ru"), ("ja", "ja")]

PROTECT_RE = [
    re.compile(r"`[^`]+`"),                      # inline code
    re.compile(r"\[[^\]]+\]\([^)]+\)"),          # markdown links
    re.compile(r"https?://\S+"),                 # bare urls
]


def protect_md(s):
    toks = []
    def rep(m):
        toks.append(m.group(0))
        return chr(0xE200 + len(toks) - 1)
    for rx in PROTECT_RE:
        s = rx.sub(rep, s)
    return s, toks


def restore_md(s, toks):
    for i, t in enumerate(toks):
        s = s.replace(chr(0xE200 + i), t)
    return s


def needs_translation(line):
    st = line.strip()
    if not st:
        return False
    if st.startswith("<") or st.startswith("```") or st.startswith("---") or st.startswith("!["):
        return False
    if st.startswith("|") and re.fullmatch(r"[\|\s:\-]+", st):
        return False
    if st.startswith("```"):
        return False
    return any(c.isalpha() for c in st)


def translate_line(line, tl):
    m = re.match(r"^(\s*)(#+\s+|[-*]\s+|\d+\.\s+)?(.*)$", line)
    indent, prefix, body = m.group(1), m.group(2) or "", m.group(3)
    table = False
    if line.strip().startswith("|"):
        cells = line.strip().strip("|").split("|")
        pieces = []
        for c in cells:
            if c.strip():
                pieces.append(translate_line(c.strip(), tl))
            else:
                pieces.append("")
        return "| " + " | ".join(pieces) + " |"
    p, toks = protect_md(body)
    t = gtx(protect(p), tl)
    if not t:
        return line
    t = restore(restore_md(t.strip(), toks))
    return indent + prefix + t


TAGLINES = {
    "ar": "نقرة واحدة. 297 أداة Windows. 12 لغة.",
    "es": "Un clic. 297 herramientas de Windows. 12 idiomas.",
    "fr": "Un clic. 297 outils Windows. 12 langues.",
    "de": "Ein Klick. 297 Windows-Tools. 12 Sprachen.",
    "zh": "一次点击。297 个 Windows 工具。12 种语言。",
    "hi": "एक क्लिक। 297 Windows टूल। 12 भाषाएँ।",
    "pt": "Um clique. 297 ferramentas do Windows. 12 idiomas.",
    "ru": "Один клик. 297 инструментов Windows. 12 языков.",
    "ja": "ワンクリック。297 個の Windows ツール。12 言語。",
}


def fix_bold(line):
    """Strip stray spaces just inside **bold** spans (machine translation often adds them)."""
    if line.count("**") < 2:
        return line
    parts = line.split("**")
    for i in range(1, len(parts), 2):
        parts[i] = parts[i].strip()
    return "**".join(parts)


def main():
    lines = SRC.split("\n")
    for code, tl in LANGS:
        out, in_fence = [], False
        for ln in lines:
            if ln.strip().startswith("```"):
                in_fence = not in_fence
                out.append(ln)
                continue
            if in_fence:
                out.append(ln)
                continue
            if needs_translation(ln):
                try:
                    ln = fix_bold(translate_line(ln, tl))
                except Exception as e:
                    print("warn", code, e)
            out.append(ln)
        text = "\n".join(out).replace("One click. 297 Windows tools. 12 languages.", TAGLINES[code])
        (ROOT / f"README.{code}.md").write_text(text, encoding="utf-8")
        print("wrote", f"README.{code}.md", flush=True)
    # Arabic: replace with a hand-written RTL README built from build/README.ar.src.md
    import subprocess
    subprocess.run([sys.executable, str(ROOT / "build" / "fix_rtl.py")], check=True)


if __name__ == "__main__":
    main()
