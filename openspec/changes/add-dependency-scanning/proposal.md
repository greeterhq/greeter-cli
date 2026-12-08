# Proposal

## Why

greeter-core now fails CI on a known gem advisory, pins every GitHub Action to a
commit SHA, and has Dependabot update both. greeter-cli has only part of that:
its `Security Test` job runs `bundle-audit`, but every action in `ci.yml` and
`cd.yml` is referenced by a movable tag, nothing opens update PRs, and no spec
says that a release cannot go out past a failed `Security Test`. `cd.yml` also
holds `contents: write` for the release and a GitHub App private key for the
announce step, so a moved action tag runs with real credentials.

## What Changes

- Keep the `Security Test` job and its `bundle-audit update` and
  `bundle-audit check` steps. `Gemfile.lock` is committed here, so the audit
  runs on the committed lockfile. Add specs that the job has no `--ignore`, no
  `continue-on-error` and no `${{` in `run:`.
- Specify and test how a release is blocked by `Security Test` today:
  `cd.yml` starts only from a completed `CI` run with conclusion `success`, and
  every other `cd.yml` job needs `package`. No `cd.yml` change is expected for
  this; the change adds the missing test.
- Add `.github/dependabot.yml` for `bundler` and `github-actions`: weekly, minor
  and patch updates grouped, label `dependencies`.
- Port `bin/check-action-pins` from greeter-core unchanged (stdlib only), with
  fixture specs.
- Pin every action in `ci.yml` and `cd.yml` to a 40-character SHA with the exact
  tag in a comment. The owner runs pinact to write the SHAs. `greeterhq/greeter-acceptance`
  reusable workflows stay on a `vX.Y.Z` suite tag.
- Add to the `lint` job: `actions/setup-go` (`go-version: stable`), install
  pinact v5.0.2, add `$(go env GOPATH)/bin` to `$GITHUB_PATH`, then
  `pinact run --fix=false --no-api -e '^greeterhq/greeter-acceptance/'`.
- Change the three existing examples in `spec/workflows/ci_contract_spec.rb` and
  `spec/workflows/cd_contract_spec.rb` that find the token step by
  `actions/create-github-app-token@v3` to match `actions/create-github-app-token@`,
  because pinning removes the tag from the `uses:` string.
- Follow-on edits that pinning forces: allow-list `bin/check-action-pins` in
  `.gitignore` (`/bin/*` ignores it today), adjust the `.github/actionlint.yaml`
  ignore patterns that match `@v3`, refresh `.talismanrc` checksums, and add a
  short README note.

`exe/` and `lib/` do not change.

greeter-core's requirement "The gem declares zero runtime dependencies" is not
reused. greeter-cli has no gemspec (no `*.gemspec` in the repository), and its
`Gemfile` declares `greeter-core` as a runtime dependency, so the requirement
does not apply.

## Non-goals

- No change to `exe/`, `lib/` or the CLI contract.
- No change to greeter-core. Its dependency-scanning spec, `bin/check-action-pins`,
  `dependabot.yml` and `ci.yml` are read only.
- No change to the Brakeman step, the acceptance gate, or the live-docs jobs
  beyond pinning their actions.
- No auto-merge for Dependabot PRs.
- No audit of consumers' lockfiles; the tarball ships `Gemfile.lock`, and
  each consumer scans its own.
- No SHAs are written by hand; pinact does that, run by the owner.

## Capabilities

### New Capabilities
- `tooling/dependency-scanning`: CI fails on known gem advisories, a release
  needs a green `Security Test`, every GitHub Action is pinned, and Dependabot
  keeps gems and actions current.

### Modified Capabilities

None. `tooling/live-docs-traceability` still says the token action is
`actions/create-github-app-token@v3`; that describes the major version and stays
true after pinning, so it is left as is.

## Impact

- `.github/workflows/ci.yml`, `.github/workflows/cd.yml`: pinned actions; `lint` gains the pinact steps.
- New: `.github/dependabot.yml`, `bin/check-action-pins`.
- `.gitignore` (allow-list), `.github/actionlint.yaml`, `.rubocop.yml` (new spec exclusions, and the script if RuboCop flags it), `.talismanrc`, `README.md`.
- New specs and fixtures under `spec/`; three lines changed in the two existing workflow contract specs; new rows in `spec/unit/support/slug_spec.rb`.
- No runtime or API change.
