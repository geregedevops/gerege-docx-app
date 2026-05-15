#!/usr/bin/env python3
"""
render-diagrams.py — Markdown preprocessor for diagrams.

Эх markdown-аас ```mermaid болон ```plantuml код блокуудыг олж тус бүрийг PNG
зураг рүү хөрвүүлж, code block-ыг `![](path)` image reference болгож солино.

Хэрэглээ:
    render-diagrams.py <in.md> <out.md> <image-dir>

Renderers:
    mermaid    → mmdc (эсвэл `npx -y @mermaid-js/mermaid-cli`) +
                  mermaid-config.json (VSCode-маяг system font, default theme)
    plantuml   → системийн plantuml (brew install plantuml)

Зургийн нэр SHA256(source + config_content)-аар → cacheable;
config өөрчилбөл cache invalidate.
"""
import hashlib
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

# ─────────────────────────────────────────────────────────────────────────
# Page-fit constraints
# ─────────────────────────────────────────────────────────────────────────
# Word docx-д PNG-г default 96 DPI-аар оруулна. Mermaid `-s 2` нь pixel-ыг
# 2x нэмдэг → 1500+ px (~16in@96DPI) болж portrait letter page-д багтахгүй,
# Word нь image-ийг тусдаа хуудсанд оруулж хоосон зай үлдээдэг.
#
# Fit-to-page: PNG-ийн pixel хэмжээг уншиж, page-ын box (6.2in × 8.0in)
# хүртэл proportional scale → pandoc-ийн `{ width=Xin height=Yin }` attribute-
# аар тогтоосон inches гаргана.

PAGE_MAX_WIDTH_IN = 6.2   # Letter usable width with 1in margins (~6.5in safe→6.2)
PAGE_MAX_HEIGHT_IN = 8.0  # Leave room for heading / caption / page break
PNG_NATIVE_DPI = 96       # Pandoc-ийн default DPI assumption
TARGET_EMBED_DPI = 180    # Word дотор хурц харагдах боловч хэт томрохгүй target
OVERSIZE_RATIO = 1.25     # Target-аас 25%+ их бол downsample хийнэ
RENDER_VERSION = "img-opt-v1"

MERMAID_BLOCK = re.compile(r"^```mermaid\s*\n(.*?)\n```$", re.DOTALL | re.MULTILINE)
PLANTUML_BLOCK = re.compile(r"^```plantuml\s*\n(.*?)\n```$", re.DOTALL | re.MULTILINE)

CONFIG_PATH = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "mermaid-config.json"
)


def find_mermaid_runner():
    try:
        subprocess.run(["mmdc", "--version"], capture_output=True, check=True, timeout=5)
        return ["mmdc"]
    except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        pass
    try:
        subprocess.run(["npx", "--version"], capture_output=True, check=True, timeout=5)
        return ["npx", "-y", "@mermaid-js/mermaid-cli"]
    except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        pass
    return None


def find_plantuml_runner():
    try:
        subprocess.run(["plantuml", "-version"], capture_output=True, check=True, timeout=5)
        return ["plantuml"]
    except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        pass
    return None


def load_config():
    if os.path.isfile(CONFIG_PATH):
        with open(CONFIG_PATH, encoding="utf-8") as f:
            return CONFIG_PATH, f.read()
    return None, ""


def _cache_path(image_dir, kind, idx, hash_input):
    digest = hashlib.sha256(hash_input).hexdigest()[:12]
    return os.path.join(image_dir, f"{kind}_{idx:02d}_{digest}.png")


def _png_size_px(path: str) -> tuple[int, int]:
    """Return (width, height) in pixels from PNG IHDR chunk."""
    with open(path, "rb") as f:
        f.seek(16)  # 8-byte signature + 4-byte length + 4-byte "IHDR"
        w, h = struct.unpack(">II", f.read(8))
    return w, h


def fit_attrs(img_path: str) -> str:
    """Compute pandoc image attribute string `{ width=Xin height=Yin }` that
    scales image proportionally to fit within PAGE_MAX_WIDTH_IN ×
    PAGE_MAX_HEIGHT_IN. Returns empty string if PNG can't be read."""
    try:
        w_px, h_px = _png_size_px(img_path)
    except Exception:
        return ""

    w_in = w_px / PNG_NATIVE_DPI
    h_in = h_px / PNG_NATIVE_DPI
    scale = min(
        PAGE_MAX_WIDTH_IN / w_in if w_in > 0 else 1.0,
        PAGE_MAX_HEIGHT_IN / h_in if h_in > 0 else 1.0,
        1.0,  # never enlarge small images
    )
    final_w = w_in * scale
    final_h = h_in * scale
    return f"{{ width={final_w:.2f}in height={final_h:.2f}in }}"


def _fit_size_in(img_path: str) -> tuple[float, float] | None:
    try:
        w_px, h_px = _png_size_px(img_path)
    except Exception:
        return None

    w_in = w_px / PNG_NATIVE_DPI
    h_in = h_px / PNG_NATIVE_DPI
    scale = min(
        PAGE_MAX_WIDTH_IN / w_in if w_in > 0 else 1.0,
        PAGE_MAX_HEIGHT_IN / h_in if h_in > 0 else 1.0,
        1.0,
    )
    return (w_in * scale, h_in * scale)


def _find_pngquant_runner():
    if shutil.which("pngquant"):
        return ["pngquant"]
    return None


def optimize_png(img_path: str) -> None:
    """PNG-г Word-д embed хийх бодит хэмжээтэй нь ойролцоо байлгаж,
    чанар алдагдуулахгүйгээр илүүдэл пиксел/байтыг бууруулна."""
    try:
        w_px, h_px = _png_size_px(img_path)
    except Exception:
        return

    fit_size = _fit_size_in(img_path)
    if fit_size is None:
        return

    target_w_px = max(1, math.ceil(fit_size[0] * TARGET_EMBED_DPI))
    target_h_px = max(1, math.ceil(fit_size[1] * TARGET_EMBED_DPI))

    if (
        w_px > target_w_px * OVERSIZE_RATIO
        or h_px > target_h_px * OVERSIZE_RATIO
    ):
        if w_px >= h_px:
            subprocess.run(
                ["sips", "--resampleWidth", str(target_w_px), img_path],
                check=True,
                capture_output=True,
                text=True,
                timeout=60,
            )
        else:
            subprocess.run(
                ["sips", "--resampleHeight", str(target_h_px), img_path],
                check=True,
                capture_output=True,
                text=True,
                timeout=60,
            )

    pngquant = _find_pngquant_runner()
    if pngquant is not None:
        subprocess.run(
            [
                *pngquant,
                "--force",
                "--skip-if-larger",
                "--speed", "1",
                "--quality", "70-95",
                "--output", img_path,
                "--",
                img_path,
            ],
            check=False,
            capture_output=True,
            text=True,
            timeout=60,
        )


def _sanitize_label_semicolons(source: str) -> str:
    """Mermaid-ийн зарим parser-д `;` нь statement terminator-аар үздэг
    учир node/message label дотор бичигдсэн `;`-ийг `&#59;` HTML entity-р
    эсков хийнэ. Дараахийг хамруулна:

    - sequenceDiagram: arrow ба Note line label
    - stateDiagram[-v2]: transition line label

    Бусад diagram type-д source-ыг өөрчлөхгүй (`;`-ийн семантик ялгаатай байж
    магадгүй учир)."""
    stripped = source.lstrip()

    if stripped.startswith("sequenceDiagram"):
        msg_line_re = re.compile(
            r"^(\s*[^\n]*?(?:->>|-->>|->|-->|-[x]|--[x])\s*[^\n]*?:)(.*)$"
        )
        note_line_re = re.compile(
            r"^(\s*Note\s+(?:over|left of|right of)\s+[^:\n]+:)(.*)$"
        )
        patterns = [msg_line_re, note_line_re]
    elif stripped.startswith("stateDiagram"):
        # `from --> to : label` маягийн transition
        transition_re = re.compile(r"^(\s*[^\n]+?-->\s*[^:\n]+?:)(.*)$")
        patterns = [transition_re]
    else:
        return source

    out_lines = []
    for line in source.split("\n"):
        matched = next((p.match(line) for p in patterns if p.match(line)), None)
        if matched and ";" in matched.group(2):
            out_lines.append(matched.group(1) + matched.group(2).replace(";", "&#59;"))
        else:
            out_lines.append(line)
    return "\n".join(out_lines)


def render_mermaid(source, image_dir, idx, runner, config_path, config_content):
    os.makedirs(image_dir, exist_ok=True)
    source = _sanitize_label_semicolons(source)
    img_path = _cache_path(
        image_dir, "mermaid", idx,
        (source + "\n---\n" + config_content + "\n---\n" + RENDER_VERSION).encode(),
    )
    if os.path.exists(img_path) and os.path.getsize(img_path) > 0:
        return os.path.abspath(img_path)

    mmd_fd, mmd_path = tempfile.mkstemp(suffix=".mmd")
    try:
        with os.fdopen(mmd_fd, "w", encoding="utf-8") as f:
            f.write(source)
        cmd = [*runner, "-i", mmd_path, "-o", img_path, "-b", "white", "-s", "2"]
        if config_path:
            cmd.extend(["-c", config_path])
        subprocess.run(cmd, check=True, capture_output=True, text=True, timeout=120)
        optimize_png(img_path)
    except subprocess.CalledProcessError as e:
        raise RuntimeError(f"mmdc failed: {e.stderr or e.stdout or e}") from e
    finally:
        if os.path.exists(mmd_path):
            os.unlink(mmd_path)

    return os.path.abspath(img_path)


def render_plantuml(source, image_dir, idx, runner):
    os.makedirs(image_dir, exist_ok=True)
    img_path = _cache_path(
        image_dir,
        "plantuml",
        idx,
        (source + "\n---\n" + RENDER_VERSION).encode(),
    )
    if os.path.exists(img_path) and os.path.getsize(img_path) > 0:
        return os.path.abspath(img_path)

    if "@startuml" not in source:
        source = "@startuml\n" + source.strip() + "\n@enduml\n"

    puml_fd, puml_path = tempfile.mkstemp(suffix=".puml")
    try:
        with os.fdopen(puml_fd, "w", encoding="utf-8") as f:
            f.write(source)
        out_dir = os.path.dirname(img_path)
        cmd = [
            *runner, "-tpng", "-nometadata", "-Sdpi=144",
            "-o", out_dir, puml_path,
        ]
        subprocess.run(cmd, check=True, capture_output=True, text=True, timeout=120)
        produced = os.path.join(
            out_dir, os.path.basename(puml_path).replace(".puml", ".png")
        )
        if not os.path.exists(produced):
            raise RuntimeError(f"plantuml output missing: {produced}")
        shutil.move(produced, img_path)
        optimize_png(img_path)
    except subprocess.CalledProcessError as e:
        raise RuntimeError(f"plantuml failed: {e.stderr or e.stdout or e}") from e
    finally:
        if os.path.exists(puml_path):
            os.unlink(puml_path)

    return os.path.abspath(img_path)


def main():
    if len(sys.argv) != 4:
        print("usage: render-diagrams.py <in.md> <out.md> <image-dir>", file=sys.stderr)
        return 2

    in_md, out_md, img_dir = sys.argv[1], sys.argv[2], sys.argv[3]

    with open(in_md, encoding="utf-8") as f:
        content = f.read()

    has_mermaid = "```mermaid" in content
    has_plantuml = "```plantuml" in content
    if not (has_mermaid or has_plantuml):
        shutil.copyfile(in_md, out_md)
        return 0

    mermaid_runner = find_mermaid_runner() if has_mermaid else None
    plantuml_runner = find_plantuml_runner() if has_plantuml else None
    config_path, config_content = load_config()

    if has_mermaid and mermaid_runner is None:
        print("⚠ mermaid runner not found — plain text fallback", file=sys.stderr)
    if has_plantuml and plantuml_runner is None:
        print("⚠ plantuml not found (brew install plantuml) — plain text fallback",
              file=sys.stderr)

    idx = [0]
    failed = [0]
    rendered = [0]

    def _replace_mermaid(m):
        idx[0] += 1
        if mermaid_runner is None:
            return m.group(0)
        try:
            img = render_mermaid(
                m.group(1), img_dir, idx[0], mermaid_runner,
                config_path, config_content,
            )
            rendered[0] += 1
            return f"![](file://{img}){fit_attrs(img)}"
        except Exception as e:
            failed[0] += 1
            print(f"⚠ mermaid block #{idx[0]}: {e}", file=sys.stderr)
            return m.group(0)

    def _replace_plantuml(m):
        idx[0] += 1
        if plantuml_runner is None:
            return m.group(0)
        try:
            img = render_plantuml(m.group(1), img_dir, idx[0], plantuml_runner)
            rendered[0] += 1
            return f"![](file://{img}){fit_attrs(img)}"
        except Exception as e:
            failed[0] += 1
            print(f"⚠ plantuml block #{idx[0]}: {e}", file=sys.stderr)
            return m.group(0)

    content = MERMAID_BLOCK.sub(_replace_mermaid, content)
    content = PLANTUML_BLOCK.sub(_replace_plantuml, content)

    with open(out_md, "w", encoding="utf-8") as f:
        f.write(content)

    if failed[0] > 0:
        print(
            f"⚠ {rendered[0]}/{idx[0]} block амжилттай ({failed[0]} fail)",
            file=sys.stderr,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
