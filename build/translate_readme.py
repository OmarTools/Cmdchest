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


def main():
    lines = SRC.split("\n")
    for code, tl in LANGS:
        out = []
        for ln in lines:
            if needs_translation(ln):
                try:
                    out.append(translate_line(ln, tl))
                except Exception as e:
                    print("warn", code, e)
                    out.append(ln)
            else:
                out.append(ln)
        (ROOT / f"README.{code}.md").write_text("\n".join(out), encoding="utf-8")
        print("wrote", f"README.{code}.md", flush=True)


if __name__ == "__main__":
    main()
