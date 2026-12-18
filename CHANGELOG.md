# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html):
breaking changes to the action's inputs, outputs or behaviour only come with a
new major version (`v2`), so `@v1` is always safe to follow.

## [Unreleased]

## [1.0.0] - 2026-12-18

First release.

### Added

- A composite GitHub Action that converts HTML slide decks to PDF with
  [decktape](https://github.com/astefanutti/decktape). It accepts:
  - Quarto sources (`.qmd`, `.Rmd`, `.ipynb`), rendered with Quarto first
  - HTML files (`.html`, `.htm`)
  - folders, with every HTML deck in them converted, and optionally rendered
    first as a Quarto project (`render: true`)
  - `http(s)` URLs, including `localhost` pages served earlier in the job
  - glob patterns such as `slides/**/*.html`
- Inputs: `input`, `output-dir`, `render`, `plugin`, `size`, `decktape-args`,
  `decktape-image`, `quarto-version`, `upload` and `artifact-name`.
- A `pdfs` output that lists the PDFs written, one absolute path per line.
- Upload of the PDFs as a workflow artifact (on by default).
- Quarto is installed only when an input needs rendering and `quarto` is not
  already on the `PATH`; `quarto-version: none` never installs it.
- `input` and `decktape-args` are split the way a shell would split them, so
  quoted paths and arguments may contain spaces. Nothing in them is run or
  expanded.
- decktape runs from a pinned image, `ghcr.io/astefanutti/decktape:3.17.0`,
  so PDFs only change when you choose to upgrade it.
- A deck named `index.html` takes its folder's name
  (`slides/intro/index.html` becomes `intro.pdf`).
- If two decks would be written to the same PDF, the action fails before
  converting anything instead of overwriting one with the other. A deck given
  twice is converted once.
- `deck2pdf.sh`, the converter the action wraps, also runs on its own on your
  machine, using Docker or `npx decktape`.

[Unreleased]: https://github.com/ernestguevarra/slides-to-pdf/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/ernestguevarra/slides-to-pdf/releases/tag/v1.0.0
