# Changelog

All notable changes to `third-angle` are documented in this file.

## [0.1.0] - 2027-01-01

### Added
- Dual-tier behavioral calibration rulesets (`compact` for always-on daily use and `full` for high-stakes audits and power-user workflows).
- Explicit Red-Team `/audit` mode in the `full` tier (`Verdict`, `Strongest Countercase`, `Weakest Assumption`, `Tradeoff`, `Concrete Next Step`).
- Cross-platform skill and manifest files for Claude Code (`.claude-plugin/plugin.json`), OpenAI Codex CLI (`agents/openai.yaml`), Antigravity, Gemini Skills, and generic system prompts (`prompts/compact.md`, `prompts/full.md`).
- Dynamic zero-dependency token footprint and savings calculator (`scripts/token-stats.mjs` and `scripts/token-stats.sh`).
- Interactive and flag-driven installers (`install.sh`, `install.ps1`, and `npx third-angle` via `bin/third-angle.mjs`) with surgical, idempotent marker injection (`<!-- third-angle:start -->` ... `<!-- third-angle:end -->`) and `--uninstall` / `--dry-run` support.
- 10-case adversarial evaluation suite (`evals/test-prompts.md`) and repository validation script (`scripts/validate.sh`).
