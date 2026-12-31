# AGENTS.md

GitMenuBar: native macOS menu-bar app for day-to-day Git workflows; Swift 6
language mode, Swift 6.4 compiler.

Commands: [Makefile](Makefile) is canonical. `make validate` is the publication
gate; `make agent-check` is quick feedback while editing. Run `make guidance-check` after
changing plans, routing, or skill metadata.

Run and release: `make install-app` builds the current checkout or worktree
and launches it. No deploy; a release is a manual `make dmg`.

GitHub: issues, PRs, and labels live on the fork `mourato/GitMenuBar`
(`origin`). `upstream` (`saihgupr/GitMenuBar`) is read-only reference; never
read its issues as ours or publish to it. Pass `-R mourato/GitMenuBar` to `gh`.

Project facts for global skills live in this file and in the `docs/agents/` files linked below.

## Execution Policy

Every implementation plan must contain an `## Execution profile` section.

## Local routing

| Before | Read |
|---|---|
| Implementation, validation, or delivery | [Project workflow facts](docs/agents/project-workflow.md) |
| Review or retro | [Coding standards](CODING_STANDARDS.md), then the [project review profile](.agents/review-profiles/thermo-gitmenubar.md) |
| Product facts, users, or scope | [PRODUCT.md](PRODUCT.md) |
| Changing UI, tokens, states, or interaction | [DESIGN.md](DESIGN.md) (Swift `Workbench*` types own token values) |
| Changing animation or motion | [docs/agents/motion.md](docs/agents/motion.md) |
| Choosing or studying a reference app | [docs/agents/reference-apps.md](docs/agents/reference-apps.md) |
| Toolchain or concurrency questions | [ADR 0007](docs/adr/0007-swift-6-4-agent-baseline.md) |
| Why a line of code is the way it is | [ADR 0026](docs/adr/0026-code-level-decisions.md) |

Source code takes no new comments; the `no_comments` lint rule enforces this,
and `.comment-baseline.json` keeps only a generated header. Put a non-obvious
constraint in an ADR and a workaround in an issue, even where a vendored skill
(such as `swift-concurrency`) suggests a code comment.
