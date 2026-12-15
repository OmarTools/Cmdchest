"""Repair translated READMEs: keep code blocks verbatim in English, localize the tagline,
and tidy bold/inline-code spacing. Hindi is hand-written; Arabic is built by fix_rtl.py."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EN = (ROOT / "README.md").read_text(encoding="utf-8")

TAGLINES = {
    "es": "Un clic. 297 herramientas de Windows. 12 idiomas.",
    "fr": "Un clic. 297 outils Windows. 12 langues.",
    "de": "Ein Klick. 297 Windows-Tools. 12 Sprachen.",
    "zh": "一次点击。297 个 Windows 工具。12 种语言。",
    "hi": "एक क्लिक। 297 विंडोज़ टूल। 12 भाषाएँ।",
    "pt": "Um clique. 297 ferramentas do Windows. 12 idiomas.",
    "ru": "Один клик. 297 инструментов Windows. 12 языков.",
    "ja": "ワンクリック。297 個の Windows ツール。12 言語。",
}

FENCE = re.compile(r"```[^\n]*\n.*?```", re.S)


def main():
    en_blocks = FENCE.findall(EN)
    for code, tagline in TAGLINES.items():
        if not (ROOT / f"README.{code}.md").exists():
            continue
        p = ROOT / f"README.{code}.md"
        text = p.read_text(encoding="utf-8")
        # 1) restore verbatim English code blocks
        blocks = FENCE.findall(text)
        assert len(blocks) == len(en_blocks), (code, len(blocks), len(en_blocks))
        it = iter(en_blocks)
        text = FENCE.sub(lambda m: next(it), text)
        # 2) localized tagline inside the hero <p>
        text = text.replace("One click. 297 Windows tools. 12 languages.", tagline)
        # 3) fix spacing around inline code inside bold: ** `x` ** -> **`x`**
        text = re.sub(r"\*\*\s+`([^`]+)`\s+\*\*", r"**`\1`**", text)
        p.write_text(text, encoding="utf-8")
        print("fixed", p.name)


if __name__ == "__main__":
    main()
