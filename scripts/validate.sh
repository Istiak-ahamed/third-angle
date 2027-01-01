#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
FAILURES=0

pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1" >&2; FAILURES=$((FAILURES + 1)); }

echo "Validating third-angle repository..."
echo ""

# 1. Validate JSON syntax (.claude-plugin/plugin.json and package.json)
for jf in ".claude-plugin/plugin.json" "package.json"; do
  if node -e "JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'))" "${REPO_ROOT}/${jf}" 2>/dev/null; then
    pass "Valid JSON: ${jf}"
  else
    fail "Invalid JSON: ${jf}"
  fi
done

# 2. Validate SKILL.md frontmatter, line limit (<500), and zero em/en-dashes
for sf in "skills/third-angle/SKILL.md" "variants/compact/SKILL.md" "variants/full/SKILL.md"; do
  full_path="${REPO_ROOT}/${sf}"
  if [[ ! -f "$full_path" ]]; then
    fail "Missing skill file: ${sf}"
    continue
  fi

  line_count=$(wc -l < "$full_path" | tr -d ' ')
  if [[ "$line_count" -ge 500 ]]; then
    fail "${sf} exceeds 500 lines (${line_count})"
  else
    pass "${sf} line count OK (${line_count} lines)"
  fi

  if node -e "
    const fs = require('fs');
    const txt = fs.readFileSync(process.argv[1], 'utf8').replace(/\r\n/g, '\n');
    const m = txt.match(/^---\n([\s\S]*?)\n---\n/);
    if (!m) process.exit(2);
    const fm = m[1];
    if (!/^name:\s*third-angle\s*$/m.test(fm)) process.exit(3);
    if (!/^description:\s*\S+/m.test(fm)) process.exit(4);
    if (/[—–]/.test(txt)) process.exit(5);
  " "$full_path"; then
    pass "${sf} frontmatter valid and zero em/en-dashes"
  else
    code=$?
    case "$code" in
      2) fail "${sf} missing YAML frontmatter block" ;;
      3) fail "${sf} frontmatter missing 'name: third-angle'" ;;
      4) fail "${sf} frontmatter missing 'description'" ;;
      5) fail "${sf} contains forbidden em-dash or en-dash" ;;
      *) fail "${sf} frontmatter check failed (code ${code})" ;;
    esac
  fi
done

# 3. Validate token & character budgets for compact and full CORE_RULE.md
if node -e "
  const { computeStats } = require('./scripts/token-stats.mjs');
" 2>/dev/null; then
  : # ESM import check handled below
fi

if node --input-type=module -e "
  import { computeStats } from './scripts/token-stats.mjs';
  const s = computeStats(process.argv[1]);
  const cc = s.compactCore;
  const fc = s.fullCore;
  const errs = [];
  if (cc.chars < 600 || cc.chars > 1000) errs.push('compact CORE_RULE chars out of 600-1000 budget: ' + cc.chars);
  if (cc.minTokens < 150 || cc.maxTokens > 250) errs.push('compact CORE_RULE est tokens out of 150-250 budget: ' + cc.minTokens + '-' + cc.maxTokens);
  if (fc.chars < 3000 || fc.chars > 4400) errs.push('full CORE_RULE chars out of 3000-4400 budget: ' + fc.chars);
  if (fc.minTokens < 750 || fc.maxTokens > 1100) errs.push('full CORE_RULE est tokens out of 750-1100 budget: ' + fc.minTokens + '-' + fc.maxTokens);
  if (errs.length) {
    console.error(errs.join('\n'));
    process.exit(1);
  }
  console.log('compact CORE_RULE: ' + cc.chars + ' chars, ' + cc.words + ' words, ~' + cc.minTokens + '-' + cc.maxTokens + ' est tokens');
  console.log('full    CORE_RULE: ' + fc.chars + ' chars, ' + fc.words + ' words, ~' + fc.minTokens + '-' + fc.maxTokens + ' est tokens');
" "$REPO_ROOT"; then
  pass "Compact and full token budgets verified"
else
  fail "Token budget check failed"
fi

# 4. Validate exact file synchronization
sync_pairs=(
  "variants/compact/CORE_RULE.md:prompts/compact.md"
  "variants/full/CORE_RULE.md:prompts/full.md"
  "variants/full/SKILL.md:skills/third-angle/SKILL.md"
)
for pair in "${sync_pairs[@]}"; do
  left="${pair%%:*}"
  right="${pair##*:}"
  if node -e "
    const fs = require('fs');
    const a = fs.readFileSync(process.argv[1],'utf8').replace(/\r\n/g,'\n');
    const b = fs.readFileSync(process.argv[2],'utf8').replace(/\r\n/g,'\n');
    if (a !== b) process.exit(1);
  " "${REPO_ROOT}/${left}" "${REPO_ROOT}/${right}"; then
    pass "Synced: ${left} == ${right}"
  else
    fail "Out of sync: ${left} != ${right}"
  fi
done

# 5. Validate marker symmetry in installers
for inst in "install.sh" "install.ps1" "bin/third-angle.mjs"; do
  if grep -qF "<!-- third-angle:start -->" "${REPO_ROOT}/${inst}" && grep -qF "<!-- third-angle:end -->" "${REPO_ROOT}/${inst}"; then
    pass "Idempotent markers present in ${inst}"
  else
    fail "Missing start/end markers in ${inst}"
  fi
done

# 6. Validate script syntax
for shf in "install.sh" "scripts/token-stats.sh" "scripts/validate.sh"; do
  if bash -n "${REPO_ROOT}/${shf}"; then
    pass "Bash syntax OK: ${shf}"
  else
    fail "Bash syntax error: ${shf}"
  fi
done

for jsf in "bin/third-angle.mjs" "scripts/token-stats.mjs"; do
  if node --check "${REPO_ROOT}/${jsf}"; then
    pass "Node syntax OK: ${jsf}"
  else
    fail "Node syntax error: ${jsf}"
  fi
done

# 7. Zero PII / local paths / API keys scan
if node -e "
  const fs = require('fs');
  const path = require('path');
  const root = process.argv[1];
  const patterns = [
    { name: 'Windows user path', re: /[A-Za-z]:\\\\Users\\\\/ },
    { name: 'macOS user path', re: /\/Users\/[A-Za-z0-9._-]+\// },
    { name: 'Linux home path', re: /\/home\/[A-Za-z0-9._-]+\// },
    { name: 'OpenAI/Anthropic key', re: /\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}\b/ },
    { name: 'Google API key', re: /\bAIza[0-9A-Za-z_-]{30,}\b/ },
    { name: 'GitHub token', re: /\bgh[pousr]_[A-Za-z0-9]{20,}\b/ }
  ];
  const hits = [];
  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.name === '.git' || entry.name === 'node_modules') continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) { walk(full); continue; }
      const rel = path.relative(root, full).replace(/\\\\/g, '/');
      if (rel === 'scripts/validate.sh') continue;
      const txt = fs.readFileSync(full, 'utf8');
      for (const p of patterns) {
        if (p.re.test(txt)) hits.push(rel + ': matched ' + p.name);
      }
    }
  }
  walk(root);
  if (hits.length) {
    console.error(hits.join('\n'));
    process.exit(1);
  }
" "$REPO_ROOT"; then
  pass "Zero PII, local paths, or secrets detected"
else
  fail "PII/path/secret scan found matches"
fi

echo ""
if [[ "$FAILURES" -gt 0 ]]; then
  echo "Validation FAILED with ${FAILURES} error(s)." >&2
  exit 1
fi
echo "All validation checks PASSED."
