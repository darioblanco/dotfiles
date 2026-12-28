.DEFAULT_GOAL := help
SHELL := /usr/bin/env bash
SCRIPTS := sweep/dot_local/bin/executable_* report/dot_local/bin/executable_agent-report agents/*.sh home/dot_config/swiftbar/executable_* claude/*.sh tests/*.sh home/dot_local/bin/executable_* home/dot_claude/modify_* home/dot_claude/executable_* home/dot_codex/modify_* home/dot_codex/rules/modify_* home/dot_gemini/antigravity-cli/modify_*

.PHONY: install-agents doctor help install brew apply diff lint check eval permissions sandbox-report install-report install-sweep install-docker-sweep

help: ## list available commands
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

install: brew ## install base tools and apply agent files
	$(MAKE) install-agents

install-report: ## install agent-report without enabling collection
	sh agents/install-report.sh

install-sweep: ## install git-worktree-sweep without enabling the nightly run
	sh agents/install-sweep.sh

install-docker-sweep: ## install docker-sweep without enabling the nightly run
	sh agents/install-sweep.sh docker-sweep

install-agents: ## apply agent settings, shared skills and Rex integration
	sh agents/install.sh

doctor: ## check agent policies, logins, skills and Rex integration
	sh agents/doctor.sh

brew: ## install everything in the Brewfile
	brew bundle --no-upgrade --file=Brewfile

apply: ## apply dotfiles to $HOME
	sh agents/install.sh --preflight
	chezmoi apply --source "$(CURDIR)" --no-tty

diff: ## show what `apply` would change in $HOME
	chezmoi diff --source "$(CURDIR)"

eval: ## test offline scenarios and their graders without running agents
	python3 -IBS -m unittest discover -s evals -v

lint: eval ## lint scripts, workflows and the Claude policy (what CI runs)
	python3 -IBS tests/test_workflows.py
	shellcheck $(SCRIPTS)
	shfmt -d $(SCRIPTS)
	actionlint
	sh claude/policy-check.sh
	sh claude/sandbox-report-test.sh
	sh tests/agents-test.sh
	sh tests/report-test.sh
	python3 -ISB -m unittest discover -s tests/report
	python3 -ISB -m unittest discover -s tests/plain_commands
	sh tests/statusline-test.sh
	sh tests/git-worktree-sweep-test.sh
	sh tests/docker-sweep-test.sh
	sh tests/codex-hooks-merge-test.sh
	sh tests/codex-policy-test.sh
	sh tests/antigravity-test.sh

permissions: ## count native user rules without printing their contents
	@sh agents/permissions.sh

sandbox-report: ## count hosts and paths the Claude sandbox blocked (DAYS=30)
	@sh claude/sandbox-report.sh

check: lint ## lint, plus Ghostty config, Codex rules and agent skills validation (needs the apps)
	PATH="/Applications/Ghostty.app/Contents/MacOS:$$PATH" ghostty +validate-config --config-file=home/dot_config/ghostty/config
	sh tests/codex-github-rules-test.sh
	claude plugin validate home/dot_agents/skills
