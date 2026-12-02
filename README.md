# Agda Playground

A browser-hosted, single-file Agda playground for demonstrations, learning, and
practice. [Try it live](https://agda-playground.vercel.app/).

The project takes a similar approach to the [JSCoq scratchpad](https://coq.vercel.app/scratchpad.html): open a browser, write
or paste a small Agda example, load it with Agda/ALS, and interact with goals,
context, commands, and diagnostics without setting up a local Agda project.

Forked from [agda-web/als-demo](https://github.com/agda-web/als-demo); developed
with AI pair-programming assistance (OpenAI Codex and Claude Code).

## Three apps, one deployment

- **Agda Playground** ([`/`](https://agda-playground.vercel.app/)) — the
  single-buffer playground described above.
- **Agda Notebook** ([`/literate`](https://agda-playground.vercel.app/literate))
  — a Jupyter-style notebook: a sequence of independent markdown and code
  cells, import/export a whole `.lagda.md` file.
- **PLFA Notebook** ([`/plfa`](https://agda-playground.vercel.app/plfa)) —
  the same notebook engine, preloaded with *[Programming Language
  Foundations in Agda](https://plfa.github.io/)*, chapter by chapter, with
  the rest of the book mounted as a read-only library so cross-chapter
  references resolve normally.

All three share one header nav to switch between them. PLFA Notebook is
opt-in for self-deployers (see [DEPLOYMENT.md](DEPLOYMENT.md)) since its
prebuilt cache is much larger than the other two apps need.

## Scope

This is intentionally not a full project-oriented IDE.

In scope:

- one source buffer backed by `/source.agda`;
- Agda/ALS interaction in the browser;
- Cubical Agda and standard-library examples;
- goal display, context display, and Agda practice shortcuts;
- browser-friendly teaching and exercise workflows.

Out of scope:

- multi-file editing;
- file explorers;
- package manager UI;
- project/workspace configuration UI;
- full VSCode feature parity.

See [PROJECT_GOAL.md](PROJECT_GOAL.md) for the reasoning behind these boundaries.

---

## Self-hosting your own deployment

Self-deployers (forking this repo to host their own version) configure
which Agda/ALS version and library combinations to bundle in
**[`deploy.config.json`](deploy.config.example.json)** (repo root, gitignored; created from `deploy.config.example.json`). The default reproduces this project's own deployment unchanged.

See [DEPLOYMENT.md](DEPLOYMENT.md) for the full deployment flow: quick
start, custom deployment, `deploy.config.json` schema, and script reference.

## Developing this project

### Prerequisites

Node.js 18–24 (the `engines` field in `package.json` specifies `>=18.0.0 <25.0.0`).

### First-time setup

```sh
npm install
npm run auto-configure
npm run setup
```

`npm run auto-configure` fetches this project's own shipped defaults
(stdlib, Cubical, agda-categories, ALS 2.8.0) into the raw layout under
`.deploy-assets/library/`/`.deploy-assets/.als/` (~300 MB); `npm run setup` zips/copies
them into `static/` for serving (~600 MB on disk after extraction). See
[DEPLOYMENT.md](DEPLOYMENT.md) for what each step does and how to supply
your own files instead.

### Common commands

```sh
npm run check
npm run build
npm run dev
npm run test
```

`dev` starts the dev server at `http://localhost:8099`. `check` runs the TypeScript/Svelte type-checker. `test` runs unit tests with Vitest.

### Browser regression tests

A dev server must be running before executing browser tests:

```sh
npm run dev -- --host 0.0.0.0 --force
```

Then in another terminal:

```sh
npm run test:browser                    # full suite
npm run test:browser:notebook           # /literate and /plfa only (also part of the full suite)
npm run test:browser:core-commands      # targeted
npm run test:browser:ci-playground      # what CI runs, with ci-notebook and ci-plfa
```

See `package.json` for the full list of targeted `test:browser:*` scripts.

Browser tests require `agent-browser` to be available on `PATH`.

For roadmap details, see [PROJECT_GOAL.md](PROJECT_GOAL.md) and [ROADMAP.md](ROADMAP.md).

## Reference

### Related projects

Tooling and dependencies this project builds on:

- [agda-web/als-demo](https://github.com/agda-web/als-demo) — upstream project this is forked from
- [agda/agda-language-server](https://github.com/agda/agda-language-server) — source of the ALS WASM binaries (v11 release, size-optimized with `wasm-opt -Oz`) that `npm run setup` downloads from this project's `als-runtime-v11` release
- [banacorn/agda-mode-vscode](https://github.com/banacorn/agda-mode-vscode) — reference for Agda interaction commands and shortcut behavior
- [agda-web/browser_wasi_shim](https://github.com/agda-web/browser_wasi_shim) — browser WASI shim used by the runtime backend

### Acknowledgments

This project embeds and redistributes the following academic software (see
[Related projects](#related-projects) above for tooling-level dependencies).
Each project requests a citation if you use it; see the linked `CITATION.cff`
files (or license, where a project has no `CITATION.cff`) for full citation
details.

- **Agda** — Agda Developers. [agda/agda](https://github.com/agda/agda),
  [CITATION.cff](https://github.com/agda/agda/blob/master/CITATION.cff)
- **Agda Standard Library** — The Agda Community.
  [agda/agda-stdlib](https://github.com/agda/agda-stdlib),
  [CITATION.cff](https://github.com/agda/agda-stdlib/blob/master/CITATION.cff)
- **Cubical Agda Library** — The Agda Community.
  [agda/cubical](https://github.com/agda/cubical),
  [CITATION.cff](https://github.com/agda/cubical/blob/master/CITATION.cff)
- **Programming Language Foundations in Agda (PLFA)** — Philip Wadler, Wen
  Kokke, Jeremy G. Siek. [plfa/plfa.github.io](https://github.com/plfa/plfa.github.io),
  licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (no
  `CITATION.cff`; content served by the `/plfa` route, opt-in via `npm run
  auto-configure -- --with-plfa` — see [DEPLOYMENT.md](DEPLOYMENT.md))

### License

MIT — see [LICENSE](LICENSE). Third-party code included or derived from elsewhere is documented in
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
