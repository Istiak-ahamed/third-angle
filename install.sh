#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
START_MARKER="<!-- third-angle:start -->"
END_MARKER="<!-- third-angle:end -->"

TIER=""
AGENT=""
SCOPE="user"
SCOPE_SET=0
DRY_RUN=0
UNINSTALL=0
SHOW_TOKENS=0

usage() {
  cat <<'EOF'
third-angle installer (macOS / Linux)

Usage:
  ./install.sh [options]

Options:
  --tier <compact|full>        Rule tier (compact = default daily; full = power-user + /audit)
  --agent <list>               Target(s): all, claude, codex, agy, gemini, print (comma-separated)
  --scope <user|project>       Install globally for user (default) or inside current directory
  --dry-run                    Preview file operations without writing anything
  --uninstall                  Surgically remove third-angle markers and skill files
  --tokens                     Print live computed token counts and exit
  -h, --help                   Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tier) TIER="${2:-}"; shift 2 ;;
    --tier=*) TIER="${1#*=}"; shift ;;
    --agent) AGENT="${2:-}"; shift 2 ;;
    --agent=*) AGENT="${1#*=}"; shift ;;
    --scope) SCOPE="${2:-}"; SCOPE_SET=1; shift 2 ;;
    --scope=*) SCOPE="${1#*=}"; SCOPE_SET=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --tokens) SHOW_TOKENS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Error: Unknown option '$1'" >&2; usage; exit 1 ;;
  esac
done

if [[ "$SHOW_TOKENS" -eq 1 ]]; then
  bash "${SCRIPT_DIR}/scripts/token-stats.sh"
  exit 0
fi

# Interactive prompts if tier or agent omitted
if [[ -z "$AGENT" || ( "$UNINSTALL" -eq 0 && -z "$TIER" ) ]]; then
  if [[ -t 0 ]]; then
    echo ""
    bash "${SCRIPT_DIR}/scripts/token-stats.sh"
    echo ""

    if [[ "$UNINSTALL" -eq 0 && -z "$TIER" ]]; then
      echo "Choose tier:"
      echo "  1) compact  [Default daily tier: saves tokens on every turn]"
      echo "  2) full     [Power-user tier: full protocol + /audit red-team mode]"
      read -r -p "Tier [1]: " tier_choice
      case "${tier_choice,,}" in
        2|full) TIER="full" ;;
        *) TIER="compact" ;;
      esac
    fi

    if [[ -z "$AGENT" ]]; then
      echo ""
      echo "Choose target platform(s):"
      echo "  1) all      (Claude Code + Codex CLI + Antigravity + Gemini Skills bundle)"
      echo "  2) claude   (Claude Code)"
      echo "  3) codex    (OpenAI Codex CLI)"
      echo "  4) agy      (Antigravity)"
      echo "  5) gemini   (Gemini Skills folder + Saved Info snippet)"
      echo "  6) print    (Print prompt to stdout for ChatGPT, Cursor, OpenCode, local LLMs)"
      read -r -p "Platform [1]: " agent_choice
      case "${agent_choice,,}" in
        ""|1) AGENT="all" ;;
        2) AGENT="claude" ;;
        3) AGENT="codex" ;;
        4) AGENT="agy" ;;
        5) AGENT="gemini" ;;
        6) AGENT="print" ;;
        *) AGENT="${agent_choice,,}" ;;
      esac
    fi

    if [[ "$SCOPE_SET" -eq 0 && "$AGENT" != "print" ]]; then
      echo ""
      echo "Install scope:"
      echo "  1) user     (Global home directory config)"
      echo "  2) project  (Current working directory)"
      read -r -p "Scope [1]: " scope_choice
      case "${scope_choice,,}" in
        2|project) SCOPE="project" ;;
        *) SCOPE="user" ;;
      esac
    fi
  else
    [[ -z "$TIER" ]] && TIER="compact"
    [[ -z "$AGENT" ]] && AGENT="all"
  fi
fi

TIER="${TIER:-compact}"
TIER="${TIER,,}"
AGENT="${AGENT,,}"
SCOPE="${SCOPE,,}"

if [[ "$UNINSTALL" -eq 0 && "$TIER" != "compact" && "$TIER" != "full" ]]; then
  echo "Error: Invalid --tier '${TIER}'. Expected 'compact' or 'full'." >&2
  exit 1
fi
if [[ "$SCOPE" != "user" && "$SCOPE" != "project" ]]; then
  echo "Error: Invalid --scope '${SCOPE}'. Expected 'user' or 'project'." >&2
  exit 1
fi

CORE_SRC="${SCRIPT_DIR}/variants/${TIER}/CORE_RULE.md"
SKILL_SRC="${SCRIPT_DIR}/variants/${TIER}/SKILL.md"

if [[ "$AGENT" == "print" ]]; then
  cat "$CORE_SRC"
  exit 0
fi

upsert_marked_block() {
  local target="$1"
  local src="$2"

  if [[ ! -f "$target" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "[dry-run] CREATE ${target} (with marked third-angle block)"
      return
    fi
    mkdir -p "$(dirname "$target")"
    {
      echo "$START_MARKER"
      cat "$src"
      echo "$END_MARKER"
    } > "$target"
    echo "[created] ${target}"
    return
  fi

  local has_start has_end
  has_start=$(grep -cF "$START_MARKER" "$target" || true)
  has_end=$(grep -cF "$END_MARKER" "$target" || true)

  if [[ "$has_start" -ne "$has_end" || "$has_start" -gt 1 ]]; then
    echo "Error: Corrupted third-angle markers in ${target}. Please inspect manually." >&2
    exit 1
  fi

  if [[ "$has_start" -eq 1 ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "[dry-run] UPDATE ${target}"
      return
    fi
    local tmp
    tmp="$(mktemp)"
    awk -v s="$START_MARKER" -v e="$END_MARKER" -v src="$src" '
      $0 == s {
        print s;
        while ((getline line < src) > 0) print line;
        close(src);
        print e;
        skip = 1;
        next;
      }
      skip && $0 == e { skip = 0; next; }
      !skip { print; }
    ' "$target" > "$tmp"
    mv "$tmp" "$target"
    echo "[updated] ${target}"
  else
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "[dry-run] APPEND ${target}"
      return
    fi
    {
      echo ""
      echo "$START_MARKER"
      cat "$src"
      echo "$END_MARKER"
    } >> "$target"
    echo "[appended] ${target}"
  fi
}

remove_marked_block() {
  local target="$1"
  if [[ ! -f "$target" ]]; then
    return
  fi
  local has_start has_end
  has_start=$(grep -cF "$START_MARKER" "$target" || true)
  has_end=$(grep -cF "$END_MARKER" "$target" || true)

  if [[ "$has_start" -eq 0 && "$has_end" -eq 0 ]]; then
    echo "[skip] No third-angle block found in ${target}"
    return
  fi
  if [[ "$has_start" -ne "$has_end" ]]; then
    echo "Error: Corrupted third-angle markers in ${target}. Please clean up manually." >&2
    exit 1
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] REMOVE marked block from ${target}"
    return
  fi
  local tmp
  tmp="$(mktemp)"
  awk -v s="$START_MARKER" -v e="$END_MARKER" '
    $0 == s { skip = 1; next; }
    skip && $0 == e { skip = 0; next; }
    !skip { print; }
  ' "$target" > "$tmp"
  mv "$tmp" "$target"
  echo "[cleaned] Removed third-angle block from ${target}"
}

install_skill_file() {
  local target="$1"
  local src="$2"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] WRITE ${target}"
    return
  fi
  mkdir -p "$(dirname "$target")"
  cp "$src" "$target"
  echo "[installed] ${target}"
}

remove_skill_file() {
  local target="$1"
  if [[ ! -f "$target" ]]; then
    echo "[skip] Not present: ${target}"
    return
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] DELETE ${target}"
    return
  fi
  rm -f "$target"
  rmdir "$(dirname "$target")" 2>/dev/null || true
  echo "[removed] ${target}"
}

IFS=',' read -r -a RAW_TARGETS <<< "$AGENT"
TARGETS=()
for item in "${RAW_TARGETS[@]}"; do
  case "$item" in
    all) TARGETS=("claude" "codex" "agy" "gemini"); break ;;
    claude|codex|agy|gemini) TARGETS+=("$item") ;;
    *) echo "Error: Invalid --agent '${item}'." >&2; exit 1 ;;
  esac
done

BASE_DIR="${HOME}"
[[ "$SCOPE" == "project" ]] && BASE_DIR="$(pwd)"

MODE_LABEL="INSTALL (${TIER})"
[[ "$UNINSTALL" -eq 1 ]] && MODE_LABEL="UNINSTALL"
DRY_LABEL=""
[[ "$DRY_RUN" -eq 1 ]] && DRY_LABEL=" | DRY-RUN"
echo ""
echo "Mode: ${MODE_LABEL} | Scope: ${SCOPE} | Targets: ${TARGETS[*]}${DRY_LABEL}"
echo ""

for t in "${TARGETS[@]}"; do
  CORE_TARGET=""
  SKILL_TARGET=""
  case "$t" in
    claude)
      SKILL_TARGET="${BASE_DIR}/.claude/skills/third-angle/SKILL.md"
      if [[ "$SCOPE" == "user" ]]; then CORE_TARGET="${HOME}/.claude/CLAUDE.md"; else CORE_TARGET="$(pwd)/CLAUDE.md"; fi
      ;;
    codex)
      SKILL_TARGET="${BASE_DIR}/.codex/skills/third-angle/SKILL.md"
      if [[ "$SCOPE" == "user" ]]; then CORE_TARGET="${HOME}/.codex/AGENTS.md"; else CORE_TARGET="$(pwd)/AGENTS.md"; fi
      ;;
    agy)
      SKILL_TARGET="${BASE_DIR}/.agents/skills/third-angle/SKILL.md"
      if [[ "$SCOPE" == "user" ]]; then CORE_TARGET="${HOME}/.gemini/GEMINI.md"; else CORE_TARGET="$(pwd)/.agents/rules/third-angle.md"; fi
      ;;
    gemini)
      SKILL_TARGET="${BASE_DIR}/third-angle-gemini-skill/third-angle/SKILL.md"
      ;;
  esac

  if [[ "$UNINSTALL" -eq 1 ]]; then
    [[ -n "$CORE_TARGET" ]] && remove_marked_block "$CORE_TARGET"
    [[ -n "$SKILL_TARGET" ]] && remove_skill_file "$SKILL_TARGET"
  else
    [[ -n "$CORE_TARGET" ]] && upsert_marked_block "$CORE_TARGET" "$CORE_SRC"
    [[ -n "$SKILL_TARGET" ]] && install_skill_file "$SKILL_TARGET" "$SKILL_SRC"
    if [[ "$t" == "gemini" ]]; then
      echo ""
      echo "--- Gemini Saved Info Snippet (copy into Gemini -> Settings -> Saved Info) ---"
      cat "$CORE_SRC"
      echo "--- End Gemini Saved Info Snippet ---"
      echo "Upload folder created at: $(dirname "$SKILL_TARGET")"
      echo ""
    fi
  fi
done

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo ""
  echo "Dry run complete. No files were changed."
else
  echo ""
  echo "Done."
fi
