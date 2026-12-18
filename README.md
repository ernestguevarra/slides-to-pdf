# slides-to-pdf

[![Test](https://github.com/ernestguevarra/slides-to-pdf/actions/workflows/test.yml/badge.svg)](https://github.com/ernestguevarra/slides-to-pdf/actions/workflows/test.yml)

A GitHub Action that turns HTML slide decks into PDFs with
[decktape](https://github.com/astefanutti/decktape). It works with anything
decktape supports (reveal.js, remark, Quarto, xaringan and others) and takes:

- **Quarto sources** (`.qmd`, `.Rmd`, `.ipynb`). They are rendered with Quarto
  first, and Quarto is installed if the runner doesn't have it.
- **HTML files** (`.html`, `.htm`).
- **Folders**. Every HTML file in them is converted, after rendering the
  folder as a Quarto project if you ask for it.
- **URLs**, including `http://localhost:…` pages served earlier in the job.
- **Glob patterns** such as `slides/**/*.html`.

The same converter, [`deck2pdf.sh`](deck2pdf.sh), also runs on your own
machine.

## Quick start

```yaml
name: Slides

on:
  push:
    branches: [main]

jobs:
  pdf:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: ernestguevarra/slides-to-pdf@v1
        with:
          input: slides/talk.qmd
```

The PDF is written next to the deck (`slides/talk.pdf`) and uploaded as a
workflow artifact named `slides-pdf`.

## Examples

### Several decks into one folder

```yaml
- uses: ernestguevarra/slides-to-pdf@v1
  with:
    input: |
      intro.qmd
      "day 2/workshop.qmd"
      presentations/*.html
    output-dir: pdf
```

Separate inputs with spaces or new lines. Quote any path that contains spaces.

### A Quarto project

```yaml
- uses: ernestguevarra/slides-to-pdf@v1
  with:
    input: slides
    render: true
```

`quarto render slides` runs first, then every HTML file in `slides/` is
converted. A deck called `index.html` takes its folder's name, so
`slides/intro/index.html` becomes `intro.pdf`.

### Decks with R or Python code

The action installs Quarto, but not the languages your decks run. Set those up
first:

```yaml
- uses: r-lib/actions/setup-r@v2
- uses: r-lib/actions/setup-r-dependencies@v2
  with:
    packages: any::rmarkdown, any::knitr
- uses: ernestguevarra/slides-to-pdf@v1
  with:
    input: slides/analysis.qmd
```

If you already install Quarto yourself (for example with a pinned version),
pass `quarto-version: none`. The action also skips its install whenever
`quarto` is already on the `PATH`.

### A live URL

```yaml
- uses: ernestguevarra/slides-to-pdf@v1
  with:
    input: https://quarto.org/docs/presentations/revealjs/demo/
    output-dir: pdf
```

PDFs of URLs go to `output-dir`, or to the workspace root if you don't set
one.

### decktape options

```yaml
- uses: ernestguevarra/slides-to-pdf@v1
  with:
    input: talk.html
    size: 1920x1080
    decktape-args: --slides 1-10 --pause 2000 --chrome-arg="--lang=en-GB"
```

`decktape-args` is split the way a shell would split it, so quote any argument
that contains spaces. Nothing in it is run or expanded. See
`decktape --help` or the
[decktape README](https://github.com/astefanutti/decktape#options) for the
options.

### Using the PDFs in later steps

```yaml
- uses: ernestguevarra/slides-to-pdf@v1
  id: slides
  with:
    input: slides/
    output-dir: pdf
    upload: false

- name: Attach the PDFs to the release
  if: startsWith(github.ref, 'refs/tags/')
  env:
    GH_TOKEN: ${{ github.token }}
    PDFS: ${{ steps.slides.outputs.pdfs }}
  run: |
    mapfile -t files <<<"$PDFS"
    gh release upload "$GITHUB_REF_NAME" "${files[@]}"
```

## Inputs

| Input | Default | Description |
|---|---|---|
| `input` | *(required)* | What to convert: `.qmd`/`.Rmd`/`.ipynb` files, `.html` files, folders, `http(s)` URLs or glob patterns, separated by spaces or new lines. Quote paths that contain spaces. |
| `output-dir` | `''` | Folder to write the PDFs to. Empty writes each PDF next to its input, and PDFs of URLs to the workspace root. |
| `render` | `false` | Render folder inputs as Quarto projects before converting them. (`.qmd` files are always rendered.) |
| `plugin` | `automatic` | decktape plugin: `automatic`, `reveal`, `remark`, `generic`, … |
| `size` | `''` | Slide size as `WIDTHxHEIGHT`, e.g. `1920x1080`. Empty uses decktape's default. |
| `decktape-args` | `''` | Extra decktape arguments, split like a shell would split them. |
| `decktape-image` | `ghcr.io/astefanutti/decktape:3.17.0` | Docker image that runs decktape. |
| `quarto-version` | `release` | Quarto version to install when an input needs rendering, or `none` to never install it. |
| `upload` | `true` | Upload the PDFs as a workflow artifact. |
| `artifact-name` | `slides-pdf` | Name of the uploaded artifact. |

## Outputs

| Output | Description |
|---|---|
| `pdfs` | The PDFs written, as absolute paths, one per line. |

## Things to know

- **Linux runners only.** decktape runs in Docker, which GitHub's macOS and
  Windows runners don't have. Use `ubuntu-*` runners, or a self-hosted runner
  with Docker.
- **The decktape version is pinned.** The default image is a fixed decktape
  release, so your PDFs only change when you choose to upgrade. To use a newer
  decktape, set `decktape-image` to a tag from
  [ghcr.io/astefanutti/decktape](https://github.com/astefanutti/decktape/pkgs/container/decktape).
  The Docker Hub image `astefanutti/decktape` stopped at 3.12.
- **PDF names must be unique.** If two decks would be written to the same PDF
  (for example `a/intro/index.html` and `b/intro/index.html` with one
  `output-dir`), the action fails before it converts anything, rather than
  overwriting one with the other. Leave out `output-dir`, so each PDF is
  written next to its deck, or convert them in separate steps.
- **Folders include every HTML file.** Quarto's support folders (`.quarto/`,
  `site_libs/`, `*_files/`) and `node_modules/` are skipped, but other pages
  in the folder, such as a website's `index.html` or `about.html`, are
  converted too. Point `input` at the slides folder, or use a glob like
  `_site/slides/**/*.html`.
- **Relative links.** The whole repository is mounted into the decktape
  container, not only the deck's folder, so links like `../styles.css` still
  work, as long as they don't point outside the repository.
- **Fragments and vertical slides.** With the `reveal` plugin, decktape gives
  each fragment step its own page only if you pass `--fragments`. Vertical
  slides each get a page.

## Running it locally

`deck2pdf.sh` is the whole converter, and the action is a thin wrapper around
it. On your own machine it uses Docker when Docker works, and otherwise
`npx decktape` (Node.js).

```bash
./deck2pdf.sh talk.qmd
./deck2pdf.sh -o pdf/ presentations/
./deck2pdf.sh https://quarto.org/docs/presentations/revealjs/demo/
./deck2pdf.sh deck.html -- --slides 1-10 --pause 2000
./deck2pdf.sh --help
```

It prints the path of each PDF it writes on stdout, and its progress on stderr.

## Development

[`.github/workflows/test.yml`](.github/workflows/test.yml) converts
[`tests/demo.qmd`](tests/demo.qmd), a four-slide deck that needs neither R
nor Python, in each supported way. It checks that the `pdfs` output lists the
expected files and that every PDF has the right number of pages:

- a `.qmd` file, with the action installing Quarto
- a quoted path with spaces, with `decktape-args`
- a folder (including `index.html` naming)
- a folder whose PDF names clash, which must fail without writing anything
- a glob plus a duplicate of one of its matches, which is converted once
- a `localhost` URL, with the artifact upload
- `deck2pdf.sh` run through `npx` instead of Docker

If you change the number of slides in the demo deck, update `DEMO_PAGES` in
the workflow.

### Releasing

Move the entries under "Unreleased" in [`CHANGELOG.md`](CHANGELOG.md) to a
new version heading. Then tag the release with its full version, and move the
major tag that users reference to it:

```bash
git tag -a v1.0.0 -m "v1.0.0"
git tag -f v1 v1.0.0
git push origin v1.0.0
git push -f origin v1
```

## License

[MIT](LICENSE). decktape, which this action runs, is MIT-licensed too.
