## 1. Red tests

The owner opens the guard (`touch tmp/allow-test-edits`) before this group and closes it (`rm tmp/allow-test-edits`) after it. The agent does neither, and does not answer any prompt on the owner's behalf. Group 1 is the only group that edits `spec/`. Commit as `test(add-dependency-scanning): ...` with the failing output (the owner commits).

- [ ] 1.1 `spec/workflows/ci_contract_spec.rb` (lines 135 and 159) and `spec/workflows/cd_contract_spec.rb` (line 111): change `'actions/create-github-app-token@v3'` to `'actions/create-github-app-token@'`; re-run `grep -rn "@v[0-9]" spec` and confirm only greeter-acceptance fixture refs remain; both specs stay green
- [ ] 1.2 Write `spec/unit/bin/check_action_pins_spec.rb` and fixtures `spec/fixtures/action_pins/{tag_only,short_sha,sha_without_comment,acceptance_refs}.yml` (acceptance at `@v1.2.3`, `@main` and a SHA), running `bin/check-action-pins` as a subprocess; show red because the script does not exist (expectation failure, not a syntax error)
- [ ] 1.3 Write `spec/workflows/dependabot_config_spec.rb` (three examples, including the `greeterhq/greeter-acceptance*` ignore on `github-actions`); show red because `.github/dependabot.yml` does not exist
- [ ] 1.4 Write `spec/workflows/security_ci_spec.rb` (Security Test job with no bypass on the committed lockfile; release path cannot run unless CI passed; real workflows pass the pin check; lint job order setup-go, go install plus `$GITHUB_PATH`, pinact), honouring `CI_WORKFLOW` and `CD_WORKFLOW` like `ci_contract_spec.rb`; show red for the pin and pinact examples
- [x] 1.5 Write `spec/security/advisory_scan_spec.rb` and fixtures `spec/fixtures/advisory/Gemfile.lock` (rack 2.0.7) and `spec/fixtures/advisory/db/gems/rack/CVE-2019-16782.yml` (copied unchanged from greeter-core's fixture; no network); this example and the Security Test and release-path examples are green on arrival because they guard current behaviour, so prove each can fail by running it once against a mutated temporary copy (for example `--ignore` added, or `conclusion == 'success'` removed) through `CI_WORKFLOW` / `CD_WORKFLOW`, and the advisory example against a fixture lockfile with a fixed version; do not commit the mutated copies
- [ ] 1.6 Add the 15 rows (4 requirement and 11 scenario headings of `tooling/dependency-scanning`) to `SLUG_REAL_HEADINGS` in `spec/unit/support/slug_spec.rb`; `bundle exec rspec spec/unit/support/slug_spec.rb` stays green
- [ ] 1.7 Add the new spec files to the existing commented exclusions in `.rubocop.yml` (not under `spec/`); `bundle exec rubocop` is clean
- [ ] 1.8 Run `bundle exec rspec`; the failures are exactly the 8 red examples (3 pin-check, workflows pin every action, pinact lint, 3 Dependabot); the owner closes the guard

## 2. Implementation

Guard closed. No edits under `spec/` or `features/`. The agent writes no SHA and does not run pinact; the owner does in 2.5.

- [x] 2.1 `bin/check-action-pins`: copy from `../greeter-core/bin/check-action-pins` unchanged (`cp`, then `diff` shows no difference), `chmod +x`; add `!/bin/check-action-pins` to `.gitignore` with a comment like the neighbours and confirm `git check-ignore bin/check-action-pins` reports nothing; if RuboCop flags it, exclude it in `.rubocop.yml` instead of editing it; `bundle exec rspec spec/unit/bin/check_action_pins_spec.rb` green
- [x] 2.2 `.github/dependabot.yml` as in design.md, with `ignore: - dependency-name: "greeterhq/greeter-acceptance*"` on `github-actions`; `spec/workflows/dependabot_config_spec.rb` green
- [x] 2.3 `ci.yml` `lint` job: after setup-ruby, add `actions/setup-go@v6` with `go-version: stable`, an "Install pinact" step (`go install github.com/suzuki-shunsuke/pinact/v5/cmd/pinact@v5.0.2` and `echo "$(go env GOPATH)/bin" >> "$GITHUB_PATH"`), and a "Lint action pins" step (`pinact run --fix=false --no-api -e '^greeterhq/greeter-acceptance/'`), all by tag; keep `Check acceptance gate ref` and RuboCop; the lint-job example is green
- [x] 2.4 Leave the `Security Test` job (including `needs: lint`) and `cd.yml` logic unchanged; verify the Security Test and release-path examples are green without edits to either file's job logic
- [ ] 2.5 Owner step: run `pinact run -e '^greeterhq/greeter-acceptance/'` (with API access) over `.github/workflows/`, review the diff, confirm every `uses:` outside greeter-acceptance is a 40-character SHA with an exact `# vX.Y.Z` comment, and the gate stays `@v0.3.0`; verify `ruby bin/check-action-pins .github/workflows/*.yml` exits 0 and the "Workflows in this repo pin every action" example is green; `bin/check-acceptance-ref` still passes
- [x] 2.6 `.github/actionlint.yaml`: change the two ignore patterns per file to match on the action name (`actions/create-github-app-token@`), not the tag; update the header comment; if `actionlint` is installed, run it on both workflows and report the result, otherwise say it was not run
- [ ] 2.7 `.talismanrc`: recompute checksums for the edited tracked files that have an entry (`.github/workflows/ci.yml`, `.github/workflows/cd.yml`, `spec/workflows/ci_contract_spec.rb`, `spec/workflows/cd_contract_spec.rb`, `spec/unit/support/slug_spec.rb`) after 2.5, since pinact changes both workflows; run `talisman --githook pre-commit` if installed and report that it scans staged changes only
- [x] 2.8 README: a short note on the Security Test job, Dependabot, and the pinning rule (`pinact run` to pin, `vX.Y.Z` for greeter-acceptance reusable workflows); verify the commands in it run as written

## 3. Verify and docs

- [ ] 3.1 `bundle exec rspec` is green (the trace check confirms every new requirement and scenario has exactly one tagged example); `git diff --stat -- exe lib` is empty
- [ ] 3.2 `bundle exec cucumber` is green (unchanged)
- [ ] 3.3 `bundle exec rubocop` is clean
- [ ] 3.4 `bundle exec bundle-audit update` then `check` run locally on the committed `Gemfile.lock` reports no advisories, or each finding is shown to the owner
- [ ] 3.5 `openspec validate add-dependency-scanning --strict --no-interactive` passes; after archive, `openspec validate --all --strict --no-interactive` passes with the written Purpose in the main spec
- [ ] 3.6 Owner confirms after merge that Dependabot version updates are enabled and both ecosystems are listed on the repository's Dependabot page
- [ ] 3.7 Record the pinact run (count of references pinned, `pinact run --check` exit code) and the first green CI run URL in the PR description; the red step is shown by the failing local output from 1.8 or a failing workflow run URL

## Workflow follow-up

- Archive after review; the delta has a `## Purpose`, so the main spec needs no placeholder.
