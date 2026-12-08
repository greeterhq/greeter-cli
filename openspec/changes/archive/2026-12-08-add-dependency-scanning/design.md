## Context

greeter-cli brings its CI to the standard greeter-core reached in its own
`add-dependency-scanning` (archived). `exe/` and `lib/` are untouched. Today:
every third-party `uses:` in `ci.yml` and `cd.yml` is a major tag (`@v5`, `@v1`,
`@v6`, `@v3`, `@v2`, and so on), the `Security Test` job exists, nothing opens update
PRs, and no spec ties a release to `Security Test`. The sources read, not edited:
greeter-core's `openspec/specs/dependency-scanning/spec.md`, `bin/check-action-pins`,
`.github/dependabot.yml`, and the `lint` job of its `ci.yml`.

## Decisions

### Capability and reused requirements
New capability `tooling/dependency-scanning` (pipeline behaviour, so under
`tooling/`, verified by RSpec examples tagged `requirement:`/`scenario:`; no
Cucumber, since nothing is CLI-observable). From greeter-core it reuses the
advisory, pin and Dependabot requirements. It does not reuse "The gem declares
zero runtime dependencies": greeter-cli has no gemspec (checked: no `*.gemspec`
in the repository) and its `Gemfile` depends on `greeter-core` at runtime.

Differences from greeter-core's wording, each because greeter-cli differs:

| greeter-core | greeter-cli | Why |
|---|---|---|
| Audits the lockfile `bundle install` creates; `Gemfile.lock` ignored | Audits the committed `Gemfile.lock` | The lockfile is tracked here (the release tarball ships it). |
| Single step `bundle-audit check --update` | Existing two steps, `bundle-audit update` then `check` | The user asked to keep the existing steps. |
| Job has no `needs`, `permissions: {contents: read}`, no `bundler-cache` | Job unchanged: `needs: lint`, bundler cache, top-level `contents: read` | The job is kept as is. |
| `publish` job `needs` includes `security` | Release gate is `cd.yml` on `workflow_run` conclusion `success` | greeter-cli publishes through `cd.yml`, not `ci.yml`. |

### Security Test job
Unchanged. The scenario "Security Test job audits the committed lockfile with no
bypass" reads `ci.yml` and asserts, for the job named "Security Test": `Gemfile.lock`
is tracked (`git ls-files --error-unmatch Gemfile.lock`); `bundle exec
bundle-audit update` comes before `bundle exec bundle-audit check`; no `bundle
update`, `bundle lock` or `bundle install --redownload` step re-resolves the
lockfile; no `--ignore` anywhere in a `run:`; no `continue-on-error` on the job
or a step; no `if:` on the job; no `${{` in any `run:`. Whitespace in `run:` is
collapsed before matching, as in greeter-core. Decided: `needs: lint` stays. A
lint failure skips the audit in that run, but a skipped dependent job does not
make the run pass: the failed `lint` job already makes the `CI` run conclude
`failure`, and `cd.yml` releases only on a `CI` conclusion of `success`, so the
release stays blocked. An advisory is reported on the next run where lint is green.

### Release is blocked by Security Test (how it is enforced today)
Enforced today, with no `cd.yml` change:
1. `cd.yml` triggers only on `workflow_run` of workflow `CI`, type `completed`.
2. The `package` job has `if: github.event.workflow_run.conclusion == 'success'`
   plus `event == 'push'`, same repository, and `head_branch` starting with `v`.
3. `gate` needs `package`; `release` needs `[package, gate]`; `announce` needs
   `[package, release]`. None overrides the default `success()` condition
   (asserted by `cd_contract_spec.rb`).
4. A `CI` run concludes `success` only if no job failed. `Security Test` has no
   `if:` and no `continue-on-error`, so it cannot be skipped or ignored. A
   failing `Security Test`, or one cancelled by `concurrency`, makes the
   conclusion `failure` or `cancelled`, so `package` is skipped and everything
   after it too.

Gap: items 2 and 3 are partly asserted (`package` has the `push` and `v*`
guard, other jobs reach `package`) but nothing asserts the `conclusion ==
'success'` clause, the `workflow_run` trigger on `CI`, or that `Security Test`
cannot be skipped. The scenario "Release path cannot run unless CI passed" adds
exactly that, in `spec/workflows/security_ci_spec.rb`. It overlaps the existing
"makes every other cd.yml job depend on package" example in `ci_contract_spec.rb`
for the reachability clause; that is accepted (different requirement, one tagged
example each). This scenario is green when written; it guards current behaviour.
It can be shown to fail with `CI_WORKFLOW` / `CD_WORKFLOW` set to a mutated copy,
the override the existing contract specs use. If a later change moves `CI` to a
different workflow name, this example fails and must change with it.

### `bin/check-action-pins`
Copied byte for byte from greeter-core (stdlib only, executable, frozen string
literal; rules in the file's header). Not edited. If RuboCop flags it, exclude
the file in `.rubocop.yml` (as `bin/security-scan` is) instead of editing it.
`.gitignore` ignores `/bin/*`, so add `!/bin/check-action-pins`.
Limit: offline it cannot check that the comment tag resolves to the SHA.

### Lint job
After checkout and setup-ruby, add (tag references; pinact pins them):
```yaml
- uses: actions/setup-go@v6
  with:
    go-version: stable
- name: Install pinact
  run: |
    go install github.com/suzuki-shunsuke/pinact/v5/cmd/pinact@v5.0.2
    echo "$(go env GOPATH)/bin" >> "$GITHUB_PATH"
- name: Lint action pins
  run: pinact run --fix=false --no-api -e '^greeterhq/greeter-acceptance/'
```
`actions/setup-go@v6` is decided (the owner pins it with pinact).
The existing `Check acceptance gate ref` step stays in `lint`.

### Pinning is the owner's step
The agent writes no SHA. New steps are written by tag. The owner runs pinact
(with API access, excluding greeter-acceptance) over `.github/workflows/`, which
rewrites every tag to SHA plus tag comment. Until then "Workflows in this repo
pin every action" and the CI `lint` step are red by design. Risk: if pinact
writes a short tag comment (for example `# v5`), `bin/check-action-pins` rejects
it. Decided: that is the intended signal and the owner fixes the comment. greeter-core
ended with exact tags (`# v5.1.0`).

`greeterhq/greeter-acceptance/.github/workflows/gate.yml@v0.3.0` stays a suite
tag. `bin/check-acceptance-ref` is unaffected: it reads the `uses:` ref of the
gate job, which does not change. The `suite-tags` ruleset on greeter-acceptance
protects `v*` tags from being moved or deleted (stated by the owner; not
re-verified here).

### Existing specs that find actions by tag
`grep -rn "@v[0-9]" spec` finds three lookups by tag, besides fixtures for
greeter-acceptance refs, which stay:
- `spec/workflows/ci_contract_spec.rb:135` and `:159` (`'actions/create-github-app-token@v3'`)
- `spec/workflows/cd_contract_spec.rb:111` (same string)

They use `start_with?`, so each becomes `'actions/create-github-app-token@'`.
Other lookups there use the action name only (`actions/upload-artifact`,
`actions/download-artifact`, `softprops/action-gh-release`, `actions/checkout`)
and keep working. These three edits are made in the red step, with the guard
open, and the examples stay green before and after pinning.

### Other files pinning touches
- `.github/actionlint.yaml` ignores two messages with a pattern ending in
  `actions/create-github-app-token@v3`. After pinning, the action string in
  actionlint's messages ends in the SHA, so the patterns stop matching and
  actionlint would fail. Decided, in scope: match on the action name, not the
  tag (the pattern ends in `actions/create-github-app-token@`). Whether actionlint runs in CI is not shown by `ci.yml` (it does not);
  it likely runs in the editor or a pre-commit hook. This is a config file, not
  a spec, so the agent edits it in the implementation step.
- `.talismanrc` has checksums for `ci.yml`, `cd.yml`, `spec/workflows/ci_contract_spec.rb`,
  `spec/workflows/cd_contract_spec.rb`, `spec/unit/support/slug_spec.rb` and
  `.kiro/steering/security-review.md`. All but the last change here. They go
  stale again when the owner runs pinact, so recompute after it.
- `.rubocop.yml`: new spec files join the existing commented exclusions
  (`RSpec/DescribeClass`, `RSpec/ExampleLength`, `RSpec/MultipleMemoizedHelpers`
  where needed). No other cop is relaxed.
- `spec/unit/support/slug_spec.rb` holds `SLUG_REAL_HEADINGS`, which must list
  every heading in `openspec/specs` and in-flight deltas. Add 15 rows (4
  requirement and 11 scenario headings). It is an existing spec, edited in the
  red step.

### Dependabot
Same file as greeter-core (bundler and github-actions; directory `/`; weekly;
label `dependencies`; group `minor-and-patch` with `update-types` minor and
patch). The owner created the label. For `github-actions`, Dependabot reads the
`# vX.Y.Z` comment and rewrites SHA and comment together. For `bundler`, the
committed lockfile means Dependabot can also bump locked versions.

Decided: the `github-actions` entry carries
```yaml
ignore:
  - dependency-name: "greeterhq/greeter-acceptance*"
```
Dependabot would otherwise bump the `gate.yml@v0.3.0` reference in `cd.yml`
without `acceptance_ref`, and `bin/check-acceptance-ref` in `lint` would fail
that PR. The owner re-pins the suite by hand, changing `gate.yml@` and
`acceptance_ref` together. The scenario "Dependabot leaves the acceptance suite
to the owner" asserts the ignore on the `github-actions` entry only (the `bundler`
entry has none). greeter-core's file has no such entry because greeter-core
calls no acceptance workflow.

### Spec-to-example map

| Spec file | Requirement slug | Scenario slug |
|---|---|---|
| `spec/security/advisory_scan_spec.rb` | ci-fails-on-a-known-advisory | advisory-in-the-lockfile-fails-and-is-named |
| `spec/workflows/security_ci_spec.rb` | ci-fails-on-a-known-advisory | security-test-job-audits-the-committed-lockfile-with-no-bypass |
| `spec/workflows/security_ci_spec.rb` | a-release-requires-a-passing-security-test | release-path-cannot-run-unless-ci-passed |
| `spec/unit/bin/check_action_pins_spec.rb` | every-action-is-pinned-to-a-commit-sha | tag-only-action-fails-the-pin-check |
| `spec/unit/bin/check_action_pins_spec.rb` | same | sha-without-an-exact-tag-comment-fails-the-pin-check |
| `spec/unit/bin/check_action_pins_spec.rb` | same | acceptance-reusable-workflows-stay-on-a-suite-tag |
| `spec/workflows/security_ci_spec.rb` | same | workflows-in-this-repo-pin-every-action |
| `spec/workflows/security_ci_spec.rb` | same | lint-job-installs-and-runs-pinact |
| `spec/workflows/dependabot_config_spec.rb` | dependabot-opens-update-prs-for-bundler-and-github-actions | both-ecosystems-update-weekly |
| `spec/workflows/dependabot_config_spec.rb` | same | minor-and-patch-updates-are-grouped-and-labelled |
| `spec/workflows/dependabot_config_spec.rb` | same | dependabot-leaves-the-acceptance-suite-to-the-owner |

Each scenario has exactly one tagged example. Fixtures:
`spec/fixtures/action_pins/{tag_only,short_sha,sha_without_comment,acceptance_refs}.yml`
and `spec/fixtures/advisory/{Gemfile.lock,db/gems/rack/CVE-2019-16782.yml}`
(the rack 2.0.7 lockfile and the advisory entry from greeter-core, same
reasoning: 2.0.7 is outside both patched ranges). The advisory spec runs the
real `bundle exec bundle-audit check <dir> --gemfile-lock Gemfile.lock --database <fixture db>`
with no `--update`, so no network. `.gitignore` does not ignore `Gemfile.lock`
here, so no exception is needed for the fixture lockfile. No example touches the network.

Expected red run, 11 new examples: red are the three pin-check examples (script
missing), "Workflows in this repo pin every action", the pinact lint example, and
the three Dependabot examples (8). Green on arrival, as guards of current behaviour:
the advisory example (`bundler-audit` is already in the bundle), the Security Test
job example and the release-path example (3). The three edited existing examples
also stay green.

## Security considerations

Reviewed with `.kiro/steering/security-review.md`. The OWASP API Top 10, input
reflection, error leakage and log-injection items concern a request handler;
greeter-cli has none in this change (no `exe/` or `lib/` change, no network).
They are not applicable. The synthetic-traffic header does not apply (no
traffic to a deployed stage), and no telemetry is added.

| # | Finding | Severity | Resolution |
|---|---|---|---|
| D1 | Unpinned actions run with credentials. `cd.yml` runs `softprops/action-gh-release` with `contents: write` and `actions/create-github-app-token` with the App private key (twice: `ci.yml` notify-docs, `cd.yml` announce). A moved tag runs new code with those. | Medium | Pin every action to a 40-character SHA with the exact tag; lint fails on tag-only; Dependabot keeps pins current. |
| D2 | The pinact `-e '^greeterhq/greeter-acceptance/'` exclusion lets any ref through, including a branch like `@main`. The gate runs with `contents: read` and receives the candidate tarball. | Medium | `bin/check-action-pins` accepts that prefix only at `vX.Y.Z` and runs against the real workflows in RSpec. `bin/check-acceptance-ref` still requires the `uses:` ref to equal `acceptance_ref`. Residual: a moved tag, covered by the `suite-tags` ruleset on greeter-acceptance (owner-stated, not verified here). |
| D3 | Dependency confusion on greeter-core: `Gemfile` has one `source 'https://rubygems.org'` and `gem 'greeter-core', '~> 0.1'`, so no second source can supply it. README documents `git:` and `path:` overrides for local use. | Low | No new source or gem. The committed lockfile pins `greeter-core 0.1.3`. Dependabot (bundler) now proposes its updates for review; the README says not to commit a `path:` source. |
| D4 | Dependabot could bump the greeter-acceptance `gate.yml` ref and leave `acceptance_ref` behind, changing the acceptance suite version without the owner's review. | Low | Decided: `ignore` for `greeterhq/greeter-acceptance*` on `github-actions`, asserted by a scenario; the owner re-pins the suite by hand. |
| D5 | Workflow injection: the new `lint` steps use no `${{ }}` in `run:`. The existing `cd.yml` already passes event data (`head_branch`, `head_sha`) through `env:` and validates the tag as `vX.Y.Z` before use. The new spec asserts no `${{` in the `Security Test` `run:` steps. | Low | No change to those paths. |
| D6 | `go install pinact@v5.0.2` fetches a tag, and `go-version: stable` floats. The module proxy and checksum database fix the content after first sight. The `lint` job holds only `contents: read` (top-level) and no secrets, and pinact runs with `--no-api` (no token). | Low, accepted | Version fixed as requested. |
| D7 | `bundle-audit update` downloads ruby-advisory-db unauthenticated over HTTPS; a tampered or unreachable database could hide an advisory or fail the run. | Low, accepted | An update failure fails the step (default `bash -e`), so a failed update blocks the run and therefore the release. A tampered database can only cause a false negative; the job holds no secrets. |
| D8 | `Security Test` has `needs: lint`, so a lint failure skips the audit in that run. | Low, accepted | A lint failure still fails the `CI` run, and `cd.yml` releases only on a successful `CI` run, so the release stays blocked. Kept by decision. |
| D9 | The lockfile is committed and ships in the release tarball (`cp ... Gemfile.lock`), so the audit result describes what users install. A fixed lockfile with an advisory fails CI before release. | None | Stated. |
| D10 | IAM scope and tokens: no new token or secret. Dependabot PRs get a read-only token and no repository secrets, so `trace` and `notify-docs` (gated to `main` and `schedule`) do not run on them. `permissions` blocks are unchanged. | None | No change. |
| D11 | Tag-only fixtures name `actions/checkout@v5` and similar; they are test data under `spec/fixtures/` and are not workflows, so Dependabot and the pin check (which runs on `.github/workflows/*.yml` only) ignore them. | None | No change. |

No secret is written to the repo, logs or artifacts.

## Risks / trade-offs
- Until the owner runs pinact, the pin examples and the CI `lint` step are red by design.
- The Ruby pin script duplicates part of pinact on purpose, so the rule is tested offline.
- A fixture advisory can drift from the live database; it proves that bundler-audit fails and names things.
- `actionlint.yaml` and `.talismanrc` need follow-up after pinning; both are in the tasks.

## Assumptions
- Capability path `tooling/dependency-scanning`; job key `security` and name `Security Test` stay.
- `actions/setup-go` is written as `@v6` (decided).
- The advisory fixture reuses greeter-core's `CVE-2019-16782` entry for rack 2.0.7, copied unchanged.
- `spec/security/` exists for the advisory example; the workflow and Dependabot examples go in `spec/workflows/`; the script spec in `spec/unit/bin/` next to `check_acceptance_ref_spec.rb`.

## Decisions on the open questions
1. Dependabot: `ignore` `greeterhq/greeter-acceptance*` on `github-actions`, with its own scenario and example; the owner re-pins the suite by hand.
2. `actionlint.yaml`: in scope; patterns match the action name, not the tag.
3. `actions/setup-go@v6`.
4. Short pinact comments are rejected by the check; the owner fixes the comment.
5. `Security Test` keeps `needs: lint`; the release stays blocked (see "Security Test job").

## Verification

Evidence recorded at archive, after PR #22 was merged to main.

- **Pinning (2.5).** The owner ran `pinact run -e '^greeterhq/greeter-acceptance/'`,
  which pinned 30 references in `ci.yml` and `cd.yml`. `pinact run --check`
  exited 0, and `bin/check-action-pins .github/workflows/*.yml` exited 0 with no
  output.
- **Talisman (2.7).** The owner added the new `ci.yml` and `cd.yml` checksums
  that Talisman printed at commit, and the commit passed Talisman.
- **Suite (3.1 to 3.3).** `bundle exec rspec`: 238 examples, 0 failures.
  `bundle exec cucumber`: 5 scenarios (5 passed), 16 steps (16 passed). RuboCop:
  59 files, no offenses. `git diff 7147933 --stat -- exe lib` is empty.
- **Audit (3.4).** `bundle-audit check --update` printed "No vulnerabilities found".
- **CI.** PR #22 checks: 12 successful. The first green runs are
  https://github.com/greeterhq/greeter-cli/actions/runs/48024159718 (pull_request)
  and https://github.com/greeterhq/greeter-cli/actions/runs/48024089370 (push).
- **PR description (3.7).** It holds the red-step output (238 examples, 8
  failures, with the eight failing examples), the mutation proofs, the pinact
  result (30 pinned, `pinact run --check` exit 0, `bin/check-action-pins` exit 0)
  and both run URLs.
- **Dependabot (3.6).** The repository's Dependabot page
  (`github.com/greeterhq/greeter-cli/network/updates`) lists two version-update
  entries, "Gemfile" (bundler) and the workflows (github-actions), so both
  ecosystems in `.github/dependabot.yml` are registered.
- **Not yet exercised.** The pinned `cd.yml` first runs at the next `v*` tag,
  because CD runs only after CI on a `v*` tag push. Until then its pinned
  actions are covered by the offline pin check, not by a CD run.
