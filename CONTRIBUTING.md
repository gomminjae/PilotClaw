# Contributing to Inlay

## Commit and PR titles

Use `<type>(<scope>): <imperative summary>` for commit subjects and PR titles. Choose the type based on the main purpose of the change and use the primary area as the scope. Examples include `feat(ios): export UIKit previews for blogs`, `fix(engine): preserve clipped text`, and `chore(workflow): define PR conventions`. Mark an incompatible change with `!` and describe the migration in the PR body and the `BREAKING CHANGE:` commit footer. [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/)

## PR labels

Use one `type:*` label that matches the PR title.

| Title type | GitHub label | Use for |
| --- | --- | --- |
| `feat` | `type:feat` | A capability or behavior added for users |
| `fix` | `type:fix` | A correction to existing behavior |
| `docs` | `type:docs` | Documentation and example instructions |
| `test` | `type:test` | Test coverage or compatibility fixtures |
| `refactor` | `type:refactor` | Internal restructuring that preserves behavior |
| `style` | `type:style` | Code formatting and whitespace |
| `perf` | `type:perf` | Performance improvements |
| `build` | `type:build` | Build tools, packaging, or dependencies |
| `ci` | `type:ci` | Continuous integration workflows |
| `chore` | `type:chore` | Other repository maintenance |
| `revert` | `type:revert` | Reverting a shipped change |

Add the primary area label. Add a second only when the PR makes a meaningful change in both areas.

| Scope | Label | Covers |
| --- | --- | --- |
| `ios` | `area:ios` | SwiftUI, UIKit, and Apple compatibility |
| `android` | `area:android` | Kotlin and Compose previews |
| `engine` | `area:engine` | Rust layout, rendering, and text |
| `web` | `area:web` | Browser integration, preview UI, and embedding |
| `cli` | `area:cli` | Commands, source discovery, builds, and export |
| `workflow` | `area:workflow` | Repository automation and contributor workflow |

Use additional labels such as `accessibility` when they are directly relevant to the change.

## PR description

- **Summary** explains the reason for the change and what a reviewer can observe. Keep it to a few bullets.
- **Verification** lists checks actually run and what they confirmed. For a browser change, include the preview path and interaction tested. A screenshot can help review a visual change. Record any relevant skipped check and its reason.
- **Issue** links the task near the end. Use `Closes #N` when the PR completes the issue and `Refs #N` when it contributes part of the work. [GitHub issue linking](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/linking-a-pull-request-to-an-issue)

Use the [PR template](.github/pull_request_template.md) in the GitHub UI or when drafting the body through the CLI or API. Add a compatibility or rollout note when reviewers need it.

## GitHub Flow

Use the GitHub default branch as the integration branch and start each change on a short-lived branch. [GitHub Flow](https://docs.github.com/en/get-started/using-github/github-flow)

1. Start from the latest remote default branch. Give each tracked task its own Orca worktree and branch named `<type>/<issue>-<slug>`, such as `feat/8-compose-counter`. For a change without an issue, use `<type>/<slug>`, such as `chore/pr-git-workflow`. The issue launcher uses the issue's `type:*` label when available and accepts `--type` to set it explicitly.
2. Keep commits scoped to the PR and check that the author identity matches the intended GitHub account before pushing. Use draft PRs when sharing work in progress.
3. Fetch the latest default branch and rebase the task branch when integration requires it. Coordinate before rewriting a published branch that others use. Use `--force-with-lease` when updating a rebased branch. Rewriting the published default branch requires explicit agreement.
4. Merge into the default branch with **Squash and merge** once the issue's acceptance criteria and relevant checks pass. Use the PR title as the squash commit title. [GitHub merge methods](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/about-merge-methods-on-github)
5. Fast-forward the primary checkout after merging and start follow-up work from the updated default branch. Use a revert PR to undo a shipped change in normal development.

## Homebrew releases

On Apple silicon, build the release CLI with the [preview toolchain](README.md#prerequisites) on PATH. Package the CLI together with its prebuilt runtime.

```sh
MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --locked --release --manifest-path engine/Cargo.toml --bin inlay
engine/target/release/inlay package ./dist/inlay-package
```

Create the release archive from inside the package directory so it contains `bin/inlay` and `share/inlay`. Publish it to the versioned GitHub release and update the URL and SHA-256 in the [Homebrew tap](https://github.com/gomminjae/homebrew-tap).
