# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'rbconfig'
require 'yaml'

# Structural checks on .github/workflows/ci.yml and cd.yml for dependency
# scanning and action pinning (add-dependency-scanning). Nothing here touches
# the network. CI_WORKFLOW / CD_WORKFLOW point the spec at other files (to
# prove the examples can fail).
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'CI security workflow' do
  # rubocop:enable RSpec/DescribeClass
  let(:repo_root) { File.expand_path('../..', __dir__) }
  let(:workflow) { YAML.safe_load_file(ci_path, aliases: false) }
  let(:cd_workflow) { YAML.safe_load_file(cd_path, aliases: false) }
  let(:jobs) { workflow.fetch('jobs') }
  let(:cd_jobs) { cd_workflow.fetch('jobs') }

  def ci_path
    ENV.fetch('CI_WORKFLOW', File.join(repo_root, '.github', 'workflows', 'ci.yml'))
  end

  def cd_path
    ENV.fetch('CD_WORKFLOW', File.join(repo_root, '.github', 'workflows', 'cd.yml'))
  end

  def security_job
    job = jobs.values.find { |candidate| candidate['name'] == 'Security Test' }
    expect(job).not_to be_nil, 'ci.yml has no job named "Security Test"'
    job || {}
  end

  def runs(job)
    job.fetch('steps', []).filter_map { |step| step['run']&.gsub(/\s+/, ' ')&.strip }
  end

  def in_order?(indexes)
    indexes.none?(&:nil?) && indexes.each_cons(2).all? { |first, second| first <= second }
  end

  def reaches_package?(name, seen = [])
    needs = Array(cd_jobs.fetch(name)['needs'])
    needs.include?('package') || (needs - seen).any? { |need| reaches_package?(need, seen + [name]) }
  end

  def tracked?(path)
    _out, status = Open3.capture2e('git', 'ls-files', '--error-unmatch', path, chdir: repo_root)
    status.success?
  end

  def step_swallows_failure?(job)
    job.key?('continue-on-error') || job.fetch('steps', []).any? { |step| step.key?('continue-on-error') }
  end

  it 'audits the committed lockfile with no bypass',
     :aggregate_failures,
     requirement: 'ci-fails-on-a-known-advisory',
     scenario: 'security-test-job-audits-the-committed-lockfile-with-no-bypass' do
    job = security_job
    commands = runs(job)
    update = commands.index { |command| command.include?('bundle exec bundle-audit update') }
    check = commands.index { |command| command.include?('bundle exec bundle-audit check') }

    expect(tracked?('Gemfile.lock')).to be(true)
    expect(in_order?([update, check])).to be(true)
    expect(commands.grep(/\bbundle\s+(update|lock)\b|--redownload/)).to be_empty
    expect(commands.join("\n")).not_to include('--ignore')
    expect(commands.join("\n")).not_to include('${{')
    expect(step_swallows_failure?(job)).to be(false)
    expect(job).not_to have_key('if')
  end

  it 'starts the release path only from a successful CI run, which includes Security Test',
     :aggregate_failures,
     requirement: 'a-release-requires-a-passing-security-test',
     scenario: 'release-path-cannot-run-unless-ci-passed' do
    trigger = cd_workflow.fetch('on')
    guard = cd_jobs.fetch('package')['if'].to_s
    job = security_job

    expect(trigger.keys).to eq(['workflow_run'])
    expect(trigger['workflow_run']).to include('workflows' => ['CI'], 'types' => ['completed'])
    expect(workflow['name']).to eq('CI')
    expect(guard).to include("github.event.workflow_run.conclusion == 'success'")
    expect(cd_jobs.keys - ['package']).to all(satisfy { |name| reaches_package?(name) })
    expect(job).not_to have_key('if')
    expect(step_swallows_failure?(job)).to be(false)
  end

  it 'pins every action in .github/workflows to a commit SHA with a tag comment',
     :aggregate_failures,
     requirement: 'every-action-is-pinned-to-a-commit-sha',
     scenario: 'workflows-in-this-repo-pin-every-action' do
    files = Dir.glob('.github/workflows/*.yml', base: repo_root).sort
    output, status = Open3.capture2e(RbConfig.ruby, File.join(repo_root, 'bin', 'check-action-pins'), *files,
                                     chdir: repo_root)

    expect(files).not_to be_empty
    expect(output).to be_empty
    expect(status.success?).to be(true)
  end

  it 'installs pinact after setup-go and runs it with the tag-only lint flags in the lint job',
     :aggregate_failures,
     requirement: 'every-action-is-pinned-to-a-commit-sha',
     scenario: 'lint-job-installs-and-runs-pinact' do
    steps = jobs.fetch('lint').fetch('steps')
    setup_go = steps.index { |step| step['uses'].to_s.start_with?('actions/setup-go@') }
    install = steps.index do |step|
      step['run'].to_s.include?('go install github.com/suzuki-shunsuke/pinact/v5/cmd/pinact@v5.0.2')
    end
    path = steps.index do |step|
      step['run'].to_s.include?('$(go env GOPATH)/bin') && step['run'].to_s.include?('$GITHUB_PATH')
    end
    lint = steps.index do |step|
      step['run'].to_s.gsub(/\s+/, ' ').include?("pinact run --fix=false --no-api -e '^greeterhq/greeter-acceptance/'")
    end

    expect(steps[setup_go || 0].dig('with', 'go-version')).to eq('stable')
    expect(in_order?([setup_go, install, path, lint])).to be(true)
  end
end
