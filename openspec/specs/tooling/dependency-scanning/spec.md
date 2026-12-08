# dependency-scanning Specification

## Purpose

Keeps greeter-cli's gems and CI actions free of known advisories and moving
references: CI fails on a gem advisory, a release cannot run past a failed
`Security Test`, every GitHub Action is pinned, and Dependabot proposes updates.

## Requirements

### Requirement: CI fails on a known advisory
A CI job named "Security Test" SHALL run `bundle exec bundle-audit update` and
then `bundle exec bundle-audit check` against the committed `Gemfile.lock`. It
SHALL fail when any gem in that lockfile has a known advisory, and the output
SHALL name the gem, its version and the advisory. The job SHALL have no bypass.

#### Scenario: Advisory in the lockfile fails and is named
- **WHEN** bundler-audit checks a fixture `Gemfile.lock` that pins a gem version covered by an advisory in a fixture advisory database, with no network
- **THEN** it exits non-zero and its output names that gem, its version and the advisory id
- Maps to: `spec/security/advisory_scan_spec.rb`

#### Scenario: Security Test job audits the committed lockfile with no bypass
- **WHEN** `.github/workflows/ci.yml` is parsed and `git ls-files` is read
- **THEN** `Gemfile.lock` is tracked, the job named "Security Test" runs `bundle exec bundle-audit update` before `bundle exec bundle-audit check` and runs no `bundle update` or `bundle lock`, passes no `--ignore`, sets no `continue-on-error` on the job or any step, has no `if:` on the job, and has no `${{` expression in any `run:` step
- Maps to: `spec/workflows/security_ci_spec.rb`

### Requirement: A release requires a passing Security Test
`cd.yml` SHALL start the release path only from a completed `CI` run whose
conclusion is `success`, for a pushed `v*` tag, and every other `cd.yml` job
SHALL depend on that path. A failed `Security Test` fails the `CI` run, so no
tarball is packaged, gated, released or announced.

#### Scenario: Release path cannot run unless CI passed
- **WHEN** `.github/workflows/cd.yml` and `.github/workflows/ci.yml` are parsed
- **THEN** `cd.yml` triggers only on `workflow_run` of `CI` with type `completed`, its `package` job runs only when `github.event.workflow_run.conclusion == 'success'`, every other `cd.yml` job reaches `package` through `needs`, and in `ci.yml` the "Security Test" job is not skipped by an `if:` and does not continue on error, so it is part of the `CI` conclusion
- Maps to: `spec/workflows/security_ci_spec.rb`

### Requirement: Every action is pinned to a commit SHA
Every `uses:` in `.github/workflows/*.yml` SHALL reference a full 40-character
commit SHA followed by the exact tag in a comment, and the `lint` job SHALL fail
when an action is referenced by tag only. Reusable workflows from
`greeterhq/greeter-acceptance` are excluded from the SHA rule and SHALL stay on
a suite tag `vX.Y.Z`.

#### Scenario: Tag-only action fails the pin check
- **WHEN** the pin check runs on a fixture workflow with `uses: actions/checkout@v5`
- **THEN** it exits non-zero and names the file, the line and the action
- Maps to: `spec/unit/bin/check_action_pins_spec.rb`

#### Scenario: SHA without an exact tag comment fails the pin check
- **WHEN** the pin check runs on a fixture workflow whose action is pinned to a 40-character SHA but has no `# vX.Y.Z` comment, or a SHA shorter than 40 characters
- **THEN** it exits non-zero and names the file, the line and the action
- Maps to: `spec/unit/bin/check_action_pins_spec.rb`

#### Scenario: Acceptance reusable workflows stay on a suite tag
- **WHEN** the pin check runs on fixture workflows that call a `greeterhq/greeter-acceptance` reusable workflow at `@v1.2.3`, at `@main`, and at a SHA
- **THEN** only the `@v1.2.3` one is accepted, and the other two are reported with file, line and action
- Maps to: `spec/unit/bin/check_action_pins_spec.rb`

#### Scenario: Workflows in this repo pin every action
- **WHEN** the pin check runs on every file in `.github/workflows/`
- **THEN** it reports no problem
- Maps to: `spec/workflows/security_ci_spec.rb`

#### Scenario: Lint job installs and runs pinact
- **WHEN** `.github/workflows/ci.yml` is parsed
- **THEN** the `lint` job uses `actions/setup-go` with `go-version: stable`, then runs `go install github.com/suzuki-shunsuke/pinact/v5/cmd/pinact@v5.0.2` and appends `$(go env GOPATH)/bin` to `$GITHUB_PATH`, then runs `pinact run --fix=false --no-api -e '^greeterhq/greeter-acceptance/'`, in that order
- Maps to: `spec/workflows/security_ci_spec.rb`

### Requirement: Dependabot opens update PRs for bundler and GitHub Actions
`.github/dependabot.yml` SHALL configure the `bundler` and `github-actions`
ecosystems so Dependabot opens update pull requests for both, weekly, with minor
and patch updates grouped and the label `dependencies`. The `github-actions`
entry SHALL ignore `greeterhq/greeter-acceptance*`, whose suite tag the owner
changes by hand.

#### Scenario: Both ecosystems update weekly
- **WHEN** `.github/dependabot.yml` is parsed
- **THEN** it is `version: 2` and has exactly the ecosystems `bundler` and `github-actions`, each for directory `/` with `schedule.interval` `weekly`
- Maps to: `spec/workflows/dependabot_config_spec.rb`

#### Scenario: Minor and patch updates are grouped and labelled
- **WHEN** `.github/dependabot.yml` is parsed
- **THEN** each ecosystem has a group whose `update-types` are exactly `minor` and `patch`, and the label `dependencies`
- Maps to: `spec/workflows/dependabot_config_spec.rb`

#### Scenario: Dependabot leaves the acceptance suite to the owner
- **WHEN** `.github/dependabot.yml` is parsed
- **THEN** the `github-actions` entry has an `ignore` item with `dependency-name` `greeterhq/greeter-acceptance*`, and the `bundler` entry has no ignore for it
- Maps to: `spec/workflows/dependabot_config_spec.rb`
