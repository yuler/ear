# AGENTS.md

Guidelines for coding agents for this repo

## Rules

### Git & PR Workflow

- **PR-first development**: All development must go through Pull Requests (PRs). Work on dedicated feature/bugfix branches; do not push directly to `main`.
- **Worktree workflow**: When writing code or experimenting with features, always run `git fetch origin main` first and create a new branch in a `git worktree` from `origin/main` (e.g. `git worktree add -b <branch> .worktree/<name> origin/main`; never branch from a potentially stale local `main`). Keep worktrees under `.worktree/` (gitignored) at the repo root, and remove the worktree immediately once the work is done and the PR is opened.
- **Commit & PR title format**: `emoji [scope] The main change` — example: `✨ [core] Adopt shared account slug tenancy for personal and team`. PR title follows the exact same format.
- **No agent trailers**: Do not add agent trailers to commits (`Made-with:`, `Co-Authored-By: Claude`, Cursor, etc.). Message body only when it adds real context.
- **Auto-PR on completion**: Once a feature or bugfix is implemented and verified (checks/tests pass), commit, push the branch, create a PR, and remove the worktree automatically unless the user explicitly says not to.
- **Per-product prefixed-tag releases & versioning**: Single source of truth for versioning is per-product Git tags (`desktop-v*`, `cli-v*`, `extension-v*`, `macos-v*`, `ios-v*`), pushed manually (use `scripts/release.sh <product> <patch|minor|major>`) or via `workflow_dispatch`. Desktop (`desktop-v*`) exclusively owns GitHub `latest`; CLI (`cli-v*`) updates rolling `cli-latest`; Extension (`extension-v*`) updates rolling `extension-latest`; macOS (`macos-v*`) triggers `web-deploy.yml` to publish its `appcast.xml` on GitHub Pages (`https://ear.yuler.dev/releases/macos/appcast.xml`) and stamp the landing page macOS Native version; iOS (`ios-v*`) uploads to TestFlight with no GitHub Release. Subprojects (`desktop/nsh.json`, `cli/Cargo.toml`, `extension/manifest.base.json`, macOS/iOS defaults) use `"0.0.0"` locally as development placeholders and have their release version dynamically injected during CI packaging.

### Code & Architecture

- **Simplicity first**: Keep everything from design to code as simple as possible. Avoid speculative over-engineering.
- **File size limit**: Keep each agent-authored file under 5,000 tokens (bytes ÷ 4). Lockfiles and generated code sit outside this limit. Split a file that would cross it by responsibility: one module per concern, helpers and types in a sibling file, and a one-line pointer in the original naming the new path.
- **Monorepo layout & tasks**: Top-level flat directories (`cli/`, `desktop/`, `macos/`, `ios/`, `extension/`, `website/`, `api/`, `scripts/`, `prototypes/`, `docs/`) managed via `mise.toml` (`mise run menu` for interactive task selection). Local installs use Canary isolation (`Ear Dev.app` with `dev.yuler.ear.dev` and `dev.yuler.ear/dev` data dir; `extension-dev` unpacked) or symlink switching (`cli:install` / `cli:install:prod` / `cli:status` for `~/.local/bin/ear`).

### Agent Behavior & Formatting

- **Clarify before assuming**: If something is unclear, ask questions.
- **Restricted skills**: Do not use superpower or other speculative-driven skills unless explicitly declared.
- **Table alignment**: Markdown tables must be auto-aligned (pad columns so pipes line up).
