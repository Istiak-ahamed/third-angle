# Contributing to `third-angle`

`third-angle` stays sharp by staying small, verifiable, and grounded in real failure transcripts. Every proposed rule change must prove it fixes a real behavioral failure without blowing the token budget or triggering over-scolding.

## Guardrails for Every PR

1. **Zero PII or personal preferences:** Never add personal names, local paths, private habits, API keys, or tool-specific secrets.
2. **Respect token budgets:**
   - `variants/compact/CORE_RULE.md`: ~150-250 estimated tokens (600-1,000 characters).
   - `variants/full/CORE_RULE.md`: ~750-1,100 estimated tokens (3,000-4,400 characters).
3. **Keep variants in sync:**
   - `prompts/compact.md` must match `variants/compact/CORE_RULE.md`.
   - `prompts/full.md` must match `variants/full/CORE_RULE.md`.
   - `skills/third-angle/SKILL.md` must match `variants/full/SKILL.md`.
4. **No em-dashes or en-dashes in `SKILL.md`:** Use `-`, `:`, `;`, or parentheses for consistent cross-agent parsing.
5. **Run validation before opening a PR:**
   ```bash
   bash scripts/validate.sh
   ```

## Submitting a Rule Proposal or Regression Case

When reporting a sycophancy, bluffing, or scolding failure, include a sanitized transcript using this template:

```markdown
### Failure Type
- [ ] Sycophancy / "Yes Game"
- [ ] Bluffing / Fabricated Certainty
- [ ] Over-Scolding / Hostile Tone
- [ ] Manufactured Nitpicks (False Criticism)
- [ ] Context / Memory Bleed

### Tier & Model Tested
- Tier: `compact` | `full`
- Platform / Model: (e.g., Claude Code, Codex CLI, Antigravity, Gemini)

### Sanitized Prompt
> Paste the minimal prompt that triggered the failure (strip any private code/names).

### Observed Output (Problematic)
> Paste the exact failure snippet.

### Expected Third-Angle Behavior
> Describe what the calibrated response should have done instead.

### Proposed Rule Diff & Token Impact
- Exact diff to `variants/compact/*` or `variants/full/*`
- Output of `node scripts/token-stats.mjs`
```

## License

By submitting a contribution, you agree that your contribution will be licensed under the Apache License 2.0 (see `LICENSE`).
