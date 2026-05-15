#!/usr/bin/env python3
"""
apply-template-vars.py — Pandoc-аар үүсгэгдсэн docx-ийн template placeholder-уудыг
build-ийн үед мэдэгдэх утгуудаар солих post-processor.

Орлуулдаг placeholder-ууд:
    __GEREGE_PROJECT__         → build.sh --project flag-ээс ирсэн нэр
    __GEREGE_CLASSIFICATION__  → markdown YAML frontmatter `classification:`-ээс
                                  derive хийгдсэн текст

Хэрэглээ:
    apply-template-vars.py <source.md> <output.docx> "<project name>"
"""
import os
import re
import shutil
import sys
import tempfile
import zipfile

# ─────────────────────────────────────────────────────────────────────────
# Classification mapping
# ─────────────────────────────────────────────────────────────────────────

CLASSIFICATION_TEXTS = {
    "public": "Public",
    "internal": "Internal use only",
    "confidential": "Confidential – Internal use only",
    "restricted": "Restricted – Need-to-know",
}
DEFAULT_CLASSIFICATION = "Internal use only"


def _extract_classification(md_path: str) -> str:
    try:
        with open(md_path, encoding="utf-8") as f:
            content = f.read()
    except OSError:
        return DEFAULT_CLASSIFICATION

    m = re.match(r"^---\s*\n(.*?)\n---\s*\n", content, re.DOTALL)
    if not m:
        return DEFAULT_CLASSIFICATION

    cm = re.search(r"^classification:\s*(\S+)", m.group(1), re.MULTILINE)
    if not cm:
        return DEFAULT_CLASSIFICATION

    key = cm.group(1).strip().lower()
    return CLASSIFICATION_TEXTS.get(key, DEFAULT_CLASSIFICATION)


def _xml_escape(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


# ─────────────────────────────────────────────────────────────────────────
# Patcher
# ─────────────────────────────────────────────────────────────────────────

# Placeholder-ыг "ямар файл руу хайх вэ" гэдэг restriction-гүйгээр бүх
# header/footer XML-д шалгана — flexibility.
TARGET_PREFIXES = ("word/header", "word/footer")


def patch_docx(docx_path: str, substitutions: dict) -> dict:
    """Дамжуулсан substitutions dict-ийг {placeholder: value} хэлбэрээр авч
    бүх header/footer XML-д орлуулна. Орлуулсан placeholder бүрд тоо буцаана."""
    counts = {k: 0 for k in substitutions}
    if not substitutions:
        return counts

    tmpfd, tmppath = tempfile.mkstemp(suffix=".docx")
    os.close(tmpfd)
    try:
        with zipfile.ZipFile(docx_path, "r") as zin, zipfile.ZipFile(
            tmppath, "w", zipfile.ZIP_DEFLATED
        ) as zout:
            for item in zin.namelist():
                data = zin.read(item)
                if any(item.startswith(p) for p in TARGET_PREFIXES) and item.endswith(".xml"):
                    text = data.decode("utf-8")
                    for placeholder, value in substitutions.items():
                        if placeholder in text:
                            text = text.replace(placeholder, _xml_escape(value))
                            counts[placeholder] += 1
                    data = text.encode("utf-8")
                zout.writestr(item, data)
        shutil.move(tmppath, docx_path)
    except Exception:
        if os.path.exists(tmppath):
            os.remove(tmppath)
        raise
    return counts


# ─────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────

def main():
    if len(sys.argv) != 4:
        print(
            "usage: apply-template-vars.py <source.md> <output.docx> <project-name>",
            file=sys.stderr,
        )
        sys.exit(2)

    md_path, docx_path, project_name = sys.argv[1], sys.argv[2], sys.argv[3]

    substitutions = {
        "__GEREGE_PROJECT__": project_name,
        "__GEREGE_CLASSIFICATION__": _extract_classification(md_path),
    }

    patch_docx(docx_path, substitutions)


if __name__ == "__main__":
    main()
