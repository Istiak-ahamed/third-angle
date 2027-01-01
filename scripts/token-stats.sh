#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if command -v node >/dev/null 2>&1; then
  exec node "${SCRIPT_DIR}/token-stats.mjs" "$@"
fi

# Pure POSIX/awk fallback when Node is unavailable
measure_file() {
  local file="$1"
  awk '
    BEGIN { chars = 0; words = 0; }
    {
      gsub(/\r$/, "", $0);
      chars += length($0) + 1;
      words += NF;
    }
    END {
      ctok = int((chars + 3) / 4);
      wtok = int(words * 1.3 + 0.5);
      lo = (ctok < wtok) ? ctok : wtok;
      hi = (ctok > wtok) ? ctok : wtok;
      printf "%d %d %d %d\n", chars, words, lo, hi;
    }
  ' "$file"
}

measure_frontmatter() {
  local file="$1"
  awk '
    BEGIN { in_fm = 0; done_fm = 0; chars = 0; words = 0; }
    NR == 1 && /^---(\r)?$/ { in_fm = 1; gsub(/\r$/, "", $0); chars += length($0) + 1; words += NF; next; }
    in_fm && !done_fm {
      gsub(/\r$/, "", $0);
      chars += length($0) + 1;
      words += NF;
      if (/^---$/) { done_fm = 1; }
    }
    END {
      ctok = int((chars + 3) / 4);
      wtok = int(words * 1.3 + 0.5);
      lo = (ctok < wtok) ? ctok : wtok;
      hi = (ctok > wtok) ? ctok : wtok;
      printf "%d %d %d %d\n", chars, words, lo, hi;
    }
  ' "$file"
}

read -r cc_chars cc_words cc_lo cc_hi < <(measure_file "${REPO_ROOT}/variants/compact/CORE_RULE.md")
read -r fc_chars fc_words fc_lo fc_hi < <(measure_file "${REPO_ROOT}/variants/full/CORE_RULE.md")
read -r cs_chars cs_words cs_lo cs_hi < <(measure_file "${REPO_ROOT}/variants/compact/SKILL.md")
read -r fs_chars fs_words fs_lo fs_hi < <(measure_file "${REPO_ROOT}/variants/full/SKILL.md")
read -r cfm_chars cfm_words cfm_lo cfm_hi < <(measure_frontmatter "${REPO_ROOT}/variants/compact/SKILL.md")
read -r ffm_chars ffm_words ffm_lo ffm_hi < <(measure_frontmatter "${REPO_ROOT}/variants/full/SKILL.md")

save_lo=$(( fc_lo - cc_lo ))
save_hi=$(( fc_hi - cc_hi ))
[ "$save_lo" -lt 0 ] && save_lo=0
[ "$save_hi" -lt 0 ] && save_hi=0

echo "Third-Angle Live Token Footprint (estimated from repo files)"
echo "Estimator: range between ~1.3 tokens/word and ~4 chars/token (estimates only)"
echo "----------------------------------------------------------------------------"
printf "%-26s %9s %8s   %s\n" "Tier & Loading Mode" "Chars" "Words" "Est. Tokens / Turn"
echo "----------------------------------------------------------------------------"
printf "%-26s %9d %8d   ~%d-%d tokens  [Default daily]\n" "compact (Always-On Core)" "$cc_chars" "$cc_words" "$cc_lo" "$cc_hi"
printf "%-26s %9d %8d   ~%d-%d tokens  [Power-user / /audit]\n" "full    (Always-On Core)" "$fc_chars" "$fc_words" "$fc_lo" "$fc_hi"
printf "%-26s %9d %8d   ~%d-%d tokens  (lazy; full body ~%d-%d)\n" "compact SKILL frontmatter" "$cfm_chars" "$cfm_words" "$cfm_lo" "$cfm_hi" "$cs_lo" "$cs_hi"
printf "%-26s %9d %8d   ~%d-%d tokens  (lazy; full body ~%d-%d)\n" "full    SKILL frontmatter" "$ffm_chars" "$ffm_words" "$ffm_lo" "$ffm_hi" "$fs_lo" "$fs_hi"
echo "----------------------------------------------------------------------------"
echo "Estimated Always-On Savings (choosing compact over full):"
echo "  - Per prompt / turn:   ~${save_lo}-${save_hi} tokens saved"
echo "  - Per 20-turn session: ~$(( save_lo * 20 ))-$(( save_hi * 20 )) tokens saved"
echo "  - Per 100-turn day:    ~$(( save_lo * 100 ))-$(( save_hi * 100 )) tokens saved"
echo ""
echo "Always-on vs. Lazy-loaded:"
echo "  - Core rules (CLAUDE.md, AGENTS.md, GEMINI.md, Saved Info) load on EVERY turn."
echo "  - SKILL.md only loads its YAML frontmatter until triggered, so full SKILL.md"
echo "    gives you the /audit red-team mode on demand with minimal always-on cost."
