#!/usr/bin/env bash
#
# deck2pdf.sh
#
# Convert HTML slide decks to PDF with decktape
# (https://github.com/astefanutti/decktape).
#
# Each INPUT can be any of:
#   *.qmd / *.Rmd / *.ipynb  rendered with `quarto render`, then converted
#   *.html / *.htm           converted as is
#   http(s):// URL           converted directly
#   directory                every *.html inside it (recursively) is converted;
#                            with --render, the directory is rendered as a
#                            Quarto project first
#
# Usage:
#   deck2pdf.sh [options] INPUT... [-- extra decktape args]
#
# Options:
#   -o, --output-dir DIR  where to write PDFs (default: next to each local
#                         input; the current directory for URLs)
#   -r, --render          render directory inputs with quarto first
#   -p, --plugin NAME     decktape plugin: automatic (default), reveal,
#                         remark, generic, ...
#   -s, --size WxH        slide size, e.g. 1920x1080 (default: decktape's)
#       --runner NAME     docker, npx or auto (default: auto, which uses
#                         docker when it is usable and npx otherwise)
#       --image IMAGE     decktape Docker image (default:
#                         ghcr.io/astefanutti/decktape:3.17.0)
#   -h, --help            show this help
#
# DECK2PDF_PLUGIN, DECK2PDF_RUNNER and DECK2PDF_IMAGE set the same defaults.
#
# A deck named index.html takes its PDF name from its folder
# (slides/intro/index.html -> intro.pdf). If two decks would be written to the
# same PDF (e.g. a/intro/index.html and b/intro/index.html with --output-dir),
# nothing is converted and the script exits with an error.
#
# The path of each PDF written is printed on stdout, one per line; progress
# messages go to stderr.
#
# Examples:
#   deck2pdf.sh talk.qmd
#   deck2pdf.sh -o pdf/ presentations/
#   deck2pdf.sh https://quarto.org/docs/presentations/revealjs/demo/
#   deck2pdf.sh deck.html -- --slides 1-10 --pause 2000

set -euo pipefail

usage() {
  awk 'NR > 2 && /^#/ { sub(/^# ?/, ""); print; next } NR > 2 { exit }' \
    "${BASH_SOURCE[0]}"
}
log() { printf '>> %s\n' "$*" >&2; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
is_url() { [[ "$1" =~ ^https?:// ]]; }

# Absolute, symlink-free path of an existing file or directory.
abspath() {
  if [[ -d "$1" ]]; then
    (cd "$1" && pwd -P)
  else
    printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"
  fi
}

# options ----------------------------------------------------------------------

OUTPUT_DIR=""
RENDER=0
PLUGIN="${DECK2PDF_PLUGIN:-automatic}"
SIZE=""
RUNNER="${DECK2PDF_RUNNER:-auto}"
IMAGE="${DECK2PDF_IMAGE:-ghcr.io/astefanutti/decktape:3.17.0}"
INPUTS=()
EXTRA=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output-dir) OUTPUT_DIR="${2:?--output-dir needs a value}"; shift 2 ;;
    -r|--render)     RENDER=1; shift ;;
    -p|--plugin)     PLUGIN="${2:?--plugin needs a value}"; shift 2 ;;
    -s|--size)       SIZE="${2:?--size needs a value}"; shift 2 ;;
    --runner)        RUNNER="${2:?--runner needs a value}"; shift 2 ;;
    --image)         IMAGE="${2:?--image needs a value}"; shift 2 ;;
    -h|--help)       usage; exit 0 ;;
    --)              shift; EXTRA=("$@"); break ;;
    -*)              die "unknown option: $1 (see --help)" ;;
    *)               INPUTS+=("$1"); shift ;;
  esac
done

if [[ ${#INPUTS[@]} -eq 0 ]]; then
  usage >&2
  exit 1
fi

case "$RUNNER" in
  auto)
    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
      RUNNER=docker
    elif command -v npx >/dev/null 2>&1; then
      RUNNER=npx
    else
      die "decktape needs either a working Docker or Node.js (npx)."
    fi
    ;;
  docker|npx) ;;
  *) die "--runner must be docker, npx or auto, not '$RUNNER'" ;;
esac

if [[ -n "$OUTPUT_DIR" ]]; then
  mkdir -p "$OUTPUT_DIR"
  OUTPUT_DIR="$(abspath "$OUTPUT_DIR")"
fi

# quarto -----------------------------------------------------------------------

need_quarto() {
  command -v quarto >/dev/null 2>&1 || die "quarto is needed to render $1"
}

# Render one source file and print the path of the HTML it produced.
render_file() {
  local src="$1" stem dir html root stamp
  need_quarto "$src"
  stem="$(basename "${src%.*}")"
  dir="$(dirname "$src")"
  stamp="$(mktemp)"

  log "Rendering $src"
  quarto render "$src" >&2

  html="$dir/$stem.html"
  if [[ ! -f "$html" || "$html" -ot "$stamp" ]]; then
    # Inside a Quarto project with an output-dir, the HTML lands elsewhere:
    # look for a freshly written <stem>.html under the project root.
    root="$dir"
    while [[ "$root" != "/" && ! -f "$root/_quarto.yml" && ! -f "$root/_quarto.yaml" ]]; do
      root="$(dirname "$root")"
    done
    [[ "$root" == "/" ]] && root="$dir"
    html="$(find "$root" -type f -name "$stem.html" -newer "$stamp" | head -n 1)"
  fi
  rm -f "$stamp"

  [[ -n "$html" && -f "$html" ]] || die "could not find the HTML rendered from $src"
  printf '%s\n' "$html"
}

# decktape ---------------------------------------------------------------------

# PDF path for a source (an absolute file path or a URL).
pdf_path_for() {
  local src="$1" name dir
  if is_url "$src"; then
    name="${src%%[?#]*}"
    name="${name%/}"
    dir="${OUTPUT_DIR:-$PWD}"
  else
    name="$src"
    dir="${OUTPUT_DIR:-$(dirname "$src")}"
  fi
  name="${name%.html}"
  name="${name%.htm}"
  # .../intro/index -> intro
  if [[ "$(basename "$name")" == "index" ]]; then
    name="$(dirname "$name")"
  fi
  name="$(basename "$name")"
  printf '%s/%s.pdf\n' "$dir" "$name"
}

# Directory to mount into the container so that relative links from the deck
# (e.g. ../styles.css) still resolve: the enclosing git repository if there is
# one, else the deck's own folder.
mount_root_for() {
  local dir top
  dir="$(dirname "$1")"
  if top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)"; then
    abspath "$top"
  else
    printf '%s\n' "$dir"
  fi
}

convert() {
  local src="$1" out="$2" target mount
  local args=("$PLUGIN" --chrome-arg=--no-sandbox --chrome-arg=--disable-dev-shm-usage)
  if [[ -n "$SIZE" ]]; then
    args+=(--size "$SIZE")
  fi
  # ${arr[@]+...} keeps `set -u` happy with an empty array on bash 3.2 (macOS).
  args+=(${EXTRA[@]+"${EXTRA[@]}"})

  if [[ "$RUNNER" == "npx" ]]; then
    npx --yes decktape "${args[@]}" "$src" "$out" >&2
    return
  fi

  # Run as the host user so the PDFs are owned by you; that uid has no home
  # in the image, which breaks Chromium's crashpad unless HOME is writable.
  local docker_args=(run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp
                     -v "$(dirname "$out"):/out")
  if is_url "$src"; then
    # Host networking lets http://localhost:PORT URLs reach the host.
    docker_args+=(--network host)
    target="$src"
  else
    mount="$(mount_root_for "$src")"
    docker_args+=(-v "$mount:/in:ro")
    target="/in/${src#"$mount"/}"
  fi
  docker "${docker_args[@]}" "$IMAGE" "${args[@]}" "$target" "/out/$(basename "$out")" >&2
}

# collect decks ----------------------------------------------------------------

SOURCES=()
for item in "${INPUTS[@]}"; do
  if is_url "$item"; then
    SOURCES+=("$item")
  elif [[ -d "$item" ]]; then
    if [[ "$RENDER" -eq 1 ]]; then
      need_quarto "$item"
      log "Rendering Quarto project $item"
      quarto render "$item" >&2
    fi
    while IFS= read -r f; do
      SOURCES+=("$(abspath "$f")")
    done < <(find "$item" -type f \( -name '*.html' -o -name '*.htm' \) \
               -not -path '*/.quarto/*' -not -path '*/site_libs/*' \
               -not -path '*_files/*' -not -path '*/node_modules/*' | sort)
  elif [[ -f "$item" ]]; then
    case "$item" in
      *.qmd|*.Qmd|*.rmd|*.Rmd|*.ipynb)
        html="$(render_file "$item")"
        SOURCES+=("$(abspath "$html")")
        ;;
      *.html|*.htm)
        SOURCES+=("$(abspath "$item")")
        ;;
      *) die "don't know how to convert $item (expected .qmd, .html, a folder or a URL)" ;;
    esac
  else
    die "no such file, folder or URL: $item"
  fi
done

[[ ${#SOURCES[@]} -gt 0 ]] || die "no HTML decks found in: ${INPUTS[*]}"

# convert ----------------------------------------------------------------------

# Work out every PDF path first, so that two decks that would overwrite each
# other's PDF are caught before anything is converted. A deck given twice
# (e.g. as a folder and as a file in it) is converted once. Plain loops rather
# than an associative array keep this working on bash 3.2 (macOS).
DECKS=()
OUTS=()
clashes=""
for src in "${SOURCES[@]}"; do
  out="$(pdf_path_for "$src")"
  dup=0
  for ((j = 0; j < ${#DECKS[@]}; j++)); do
    if [[ "${DECKS[$j]}" == "$src" ]]; then
      dup=1
    elif [[ "${OUTS[$j]}" == "$out" ]]; then
      clashes+="$(printf '\n  %s\n  %s\n    both -> %s' "${DECKS[$j]}" "$src" "$out")"
    fi
  done
  if [[ "$dup" -eq 0 ]]; then
    DECKS+=("$src")
    OUTS+=("$out")
  fi
done
[[ -z "$clashes" ]] || die "these decks would overwrite each other's PDF:$clashes
Convert them in separate runs with different output folders, or leave out
--output-dir so that each PDF is written next to its deck."

log "Using decktape via $RUNNER (plugin: $PLUGIN)"
for ((i = 0; i < ${#DECKS[@]}; i++)); do
  src="${DECKS[$i]}"
  out="${OUTS[$i]}"
  mkdir -p "$(dirname "$out")"
  log "$src -> $out"
  convert "$src" "$out"
  printf '%s\n' "$out"
done

log "Done: ${#DECKS[@]} PDF(s) written."
