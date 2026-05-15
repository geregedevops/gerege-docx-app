#!/usr/bin/env bash
#
# gerege-doc-toolkit/scripts/build.sh
#
# Markdown source-ыг Гэрэгэ Системс ХХК-ийн стандарт template-аар
# .docx (Word) формат руу хөрвүүлнэ.
#
# Хэрэглээ:
#   ./scripts/build.sh <input>                        # input нь файл / фолдер
#   ./scripts/build.sh -o <out_dir> <input>            # custom output dir
#   ./scripts/build.sh -h                              # help
#
# Жишээ:
#   ./scripts/build.sh examples/                       # бүх example-ыг
#   ./scripts/build.sh docs/policy.md                  # нэг файл
#   ./scripts/build.sh -o /tmp/out docs/                # custom output
#

set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────
# Setup
# ─────────────────────────────────────────────────────────────────────────

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLKIT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TEMPLATE="${TOOLKIT_DIR}/template/gerege-document-template.docx"
LUA_FILTER="${SCRIPT_DIR}/cover-page.lua"
DEFAULT_OUTPUT="dist"

# ─────────────────────────────────────────────────────────────────────────
# Help
# ─────────────────────────────────────────────────────────────────────────

usage() {
  cat <<'EOF'
gerege-doc-toolkit — Markdown → DOCX builder

USAGE:
    ./scripts/build.sh [OPTIONS] <input>

ARGUMENTS:
    <input>             .md файл эсвэл .md файлуудтай фолдер

OPTIONS:
    -o, --output DIR    Output фолдер (default: ./dist)
    -t, --template FILE Custom template файл
    -f, --filter FILE   Custom Lua filter
    -v, --verbose       Pandoc-ийн warning-уудыг харуулах
    -p, --project NAME  Header дээрх project name (жишээ: "e-ID Mongolia v2")
        --no-diagrams   Mermaid / PlantUML preprocess-ийг алгасах
        --pdf           DOCX-тэй зэрэгцээ PDF мөн үүсгэх (LibreOffice шаардана)
    -h, --help          Энэ help-ийг харуулах

EXAMPLES:
    ./scripts/build.sh examples/
    ./scripts/build.sh -o /tmp/out docs/policy.md
    ./scripts/build.sh --output build/docs docs/
    ./scripts/build.sh --project "e-ID Mongolia v2" docs/
    ./scripts/build.sh --pdf docs/            # DOCX + PDF

REQUIREMENTS:
    pandoc 3.0+         (brew install pandoc)
    libreoffice         (зөвхөн --pdf flag-тай үед; brew install --cask libreoffice)
EOF
}

# ─────────────────────────────────────────────────────────────────────────
# Parse args
# ─────────────────────────────────────────────────────────────────────────

OUTPUT_DIR="${DEFAULT_OUTPUT}"
VERBOSE=0
GENERATE_PDF=0
RENDER_DIAGRAMS=1
PROJECT_NAME=""
INPUT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage; exit 0
      ;;
    -o|--output)
      OUTPUT_DIR="$2"; shift 2
      ;;
    -t|--template)
      TEMPLATE="$2"; shift 2
      ;;
    -f|--filter)
      LUA_FILTER="$2"; shift 2
      ;;
    -v|--verbose)
      VERBOSE=1; shift
      ;;
    -p|--project)
      PROJECT_NAME="$2"; shift 2
      ;;
    --no-diagrams)
      RENDER_DIAGRAMS=0; shift
      ;;
    --pdf)
      GENERATE_PDF=1; shift
      ;;
    -*)
      echo "✗ Үл мэдэгдэх option: $1" >&2
      echo "  Help: ./scripts/build.sh --help" >&2
      exit 1
      ;;
    *)
      if [[ -z "${INPUT}" ]]; then
        INPUT="$1"
      else
        echo "✗ Олон input өгөгдсөн: '${INPUT}' ба '$1'" >&2
        exit 1
      fi
      shift
      ;;
  esac
done

if [[ -z "${INPUT}" ]]; then
  echo "✗ Input өгөгдөөгүй." >&2
  usage
  exit 1
fi

# ─────────────────────────────────────────────────────────────────────────
# Validate
# ─────────────────────────────────────────────────────────────────────────

if ! command -v pandoc >/dev/null 2>&1; then
  echo "✗ pandoc олдсонгүй." >&2
  echo "  Суулгах: brew install pandoc  (macOS)" >&2
  echo "          sudo apt install pandoc  (Ubuntu)" >&2
  exit 1
fi

if [[ ! -f "${TEMPLATE}" ]]; then
  echo "✗ Template файл олдсонгүй: ${TEMPLATE}" >&2
  exit 1
fi

if [[ ! -f "${LUA_FILTER}" ]]; then
  echo "✗ Lua filter олдсонгүй: ${LUA_FILTER}" >&2
  exit 1
fi

if [[ ! -e "${INPUT}" ]]; then
  echo "✗ Input олдсонгүй: ${INPUT}" >&2
  exit 1
fi

# ─────────────────────────────────────────────────────────────────────────
# Pandoc args
# ─────────────────────────────────────────────────────────────────────────

PANDOC_ARGS=(
  --from=gfm+tex_math_dollars+yaml_metadata_block+attributes
  --to=docx
  --standalone
  --reference-doc="${TEMPLATE}"
  --lua-filter="${LUA_FILTER}"
)

if [[ "${VERBOSE}" -eq 0 ]]; then
  PANDOC_QUIET="2>/dev/null"
else
  PANDOC_QUIET=""
fi

# ─────────────────────────────────────────────────────────────────────────
# Convert function
# ─────────────────────────────────────────────────────────────────────────

POSTPROCESS_SCRIPT="${SCRIPT_DIR}/apply-template-vars.py"
DIAGRAMS_SCRIPT="${SCRIPT_DIR}/render-diagrams.py"
DIAGRAM_CACHE_DIR="${TOOLKIT_DIR}/.diagram-cache"

convert_one() {
  local md="$1"
  local rel="$2"
  local out="${OUTPUT_DIR}/${rel%.md}.docx"

  mkdir -p "$(dirname "${out}")"

  # ─── Diagram preprocess (mermaid + plantuml) ────────────────────────
  # ```mermaid эсвэл ```plantuml блок-уудыг PNG-руу хөрвүүлээд
  # `![](path)` reference-ээр сольж тусдаа temp .md үүсгэнэ.
  local src_md="${md}"
  local tmp_md=""
  if [[ "${RENDER_DIAGRAMS}" -eq 1 ]] \
      && grep -qE '^```(mermaid|plantuml)' "${md}" 2>/dev/null \
      && [[ -x "${DIAGRAMS_SCRIPT}" ]] \
      && command -v python3 >/dev/null 2>&1; then
    tmp_md="$(mktemp -t gerege-dia.XXXXXX).md"
    if python3 "${DIAGRAMS_SCRIPT}" "${md}" "${tmp_md}" "${DIAGRAM_CACHE_DIR}" \
         >&2; then
      src_md="${tmp_md}"
    fi
  fi

  # ─── Pandoc ─────────────────────────────────────────────────────────
  if [[ "${VERBOSE}" -eq 1 ]]; then
    pandoc "${PANDOC_ARGS[@]}" "${src_md}" -o "${out}"
  else
    pandoc "${PANDOC_ARGS[@]}" "${src_md}" -o "${out}" 2>/dev/null
  fi

  [[ -n "${tmp_md}" ]] && rm -f "${tmp_md}"

  # ─── Post-process: placeholder substitutions ────────────────────────
  if [[ -x "${POSTPROCESS_SCRIPT}" ]] && command -v python3 >/dev/null 2>&1; then
    python3 "${POSTPROCESS_SCRIPT}" "${md}" "${out}" "${PROJECT_NAME}" 2>/dev/null || true
  fi
}

# ─────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────

count=0
fail=0

if [[ -f "${INPUT}" ]]; then
  # Single file
  if [[ "${INPUT}" != *.md ]]; then
    echo "✗ Markdown (.md) файл биш: ${INPUT}" >&2
    exit 1
  fi
  if convert_one "${INPUT}" "$(basename "${INPUT}")"; then
    out="${OUTPUT_DIR}/$(basename "${INPUT%.md}").docx"
    echo "✓ ${INPUT}  →  ${out}"
    count=1
  else
    echo "✗ ${INPUT}" >&2
    fail=1
  fi

elif [[ -d "${INPUT}" ]]; then
  # Folder — recursive
  base="${INPUT%/}"
  while IFS= read -r -d '' md; do
    rel="${md#${base}/}"

    # Skip output directory if nested + special folders
    case "${rel}" in
      "${OUTPUT_DIR}/"*) continue ;;
      */node_modules/*) continue ;;
      */.git/*) continue ;;
      # Template files contain unfilled <<TBD>> placeholders that
      # break YAML parse. User copy-аад placeholder сольсны дараа build.
      */templates/*) continue ;;
      templates/*) continue ;;
    esac

    if convert_one "${md}" "${rel}"; then
      out="${OUTPUT_DIR}/${rel%.md}.docx"
      echo "✓ ${rel}"
      count=$((count + 1))
    else
      echo "✗ ${rel}" >&2
      fail=$((fail + 1))
    fi
  done < <(find "${base}" -type f -name "*.md" -print0)
else
  echo "✗ Файл/фолдер биш: ${INPUT}" >&2
  exit 1
fi

# ─────────────────────────────────────────────────────────────────────────
# PDF generation (LibreOffice headless)
# ─────────────────────────────────────────────────────────────────────────

pdf_count=0
pdf_fail=0
pdf_skipped=0

if [[ ${GENERATE_PDF} -eq 1 ]] && [[ ${count} -gt 0 ]]; then
  SOFFICE_BIN=""
  for cand in soffice libreoffice /Applications/LibreOffice.app/Contents/MacOS/soffice; do
    if command -v "${cand}" >/dev/null 2>&1 || [[ -x "${cand}" ]]; then
      SOFFICE_BIN="${cand}"
      break
    fi
  done

  if [[ -z "${SOFFICE_BIN}" ]]; then
    echo ""
    echo "ℹ LibreOffice олдсонгүй — PDF үүсгэхгүй (DOCX-ийн дараа дахин ажиллуулна)."
    echo "  Суулгах:  brew install --cask libreoffice"
    pdf_skipped=1
  else
    echo ""
    echo "→ DOCX → PDF хөрвүүлж байна (${SOFFICE_BIN})..."

    # Per-directory batch convert. soffice-ийн --outdir нь flat учир docx бүхий
    # subdir бүрд тус тусад нь дуудна. Concurrency-ийг тойрохын тулд тус бүрд
    # тусдаа UserInstallation profile.
    while IFS= read -r -d '' dir; do
      shopt -s nullglob
      docx_files=("${dir}"/*.docx)
      shopt -u nullglob
      [[ ${#docx_files[@]} -gt 0 ]] || continue

      profile="$(mktemp -d -t lo-profile.XXXXXX)"
      if "${SOFFICE_BIN}" --headless \
           "-env:UserInstallation=file://${profile}" \
           --convert-to pdf --outdir "${dir}" "${docx_files[@]}" \
           >/dev/null 2>&1; then
        for d in "${docx_files[@]}"; do
          if [[ -f "${d%.docx}.pdf" ]]; then
            pdf_count=$((pdf_count + 1))
          else
            pdf_fail=$((pdf_fail + 1))
            echo "✗ PDF: ${d#${OUTPUT_DIR}/}" >&2
          fi
        done
      else
        pdf_fail=$((pdf_fail + ${#docx_files[@]}))
        echo "✗ PDF batch fail in: ${dir}" >&2
      fi
      rm -rf "${profile}"
    done < <(find "${OUTPUT_DIR}" -type d -print0)
  fi
fi

# ─────────────────────────────────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────────────────────────────────

echo ""
if [[ ${fail} -eq 0 ]]; then
  echo "✓ ${count} DOCX Gerege template-аар хөрвүүлсэн"
else
  echo "⚠ DOCX: ${count} амжилттай, ${fail} амжилтгүй"
fi

if [[ ${GENERATE_PDF} -eq 1 ]] && [[ ${pdf_skipped} -eq 0 ]]; then
  if [[ ${pdf_fail} -eq 0 ]]; then
    echo "✓ ${pdf_count} PDF үүсгэсэн"
  else
    echo "⚠ PDF: ${pdf_count} амжилттай, ${pdf_fail} амжилтгүй"
  fi
fi

echo "  Output: ${OUTPUT_DIR}/"
echo "  Template: $(basename "${TEMPLATE}")"

if [[ ${fail} -gt 0 ]] || [[ ${pdf_fail} -gt 0 ]]; then
  exit 1
fi
