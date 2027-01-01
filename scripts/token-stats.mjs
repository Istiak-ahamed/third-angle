#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, '..');

export function analyzeText(text) {
  const normalized = text.replace(/\r\n/g, '\n');
  const bytes = Buffer.byteLength(normalized, 'utf8');
  const chars = normalized.length;
  const trimmed = normalized.trim();
  const words = trimmed ? trimmed.split(/\s+/).length : 0;
  const charTokens = Math.ceil(chars / 4);
  const wordTokens = Math.round(words * 1.3);
  const minTokens = Math.min(charTokens, wordTokens);
  const maxTokens = Math.max(charTokens, wordTokens);
  return { bytes, chars, words, charTokens, wordTokens, minTokens, maxTokens };
}

export function extractFrontmatter(text) {
  const normalized = text.replace(/\r\n/g, '\n');
  const match = normalized.match(/^---\n([\s\S]*?)\n---\n?/);
  return match ? match[0] : '';
}

export function computeStats(rootDir = REPO_ROOT) {
  const read = (rel) => fs.readFileSync(path.join(rootDir, rel), 'utf8');

  const compactCore = analyzeText(read('variants/compact/CORE_RULE.md'));
  const fullCore = analyzeText(read('variants/full/CORE_RULE.md'));
  const compactSkillText = read('variants/compact/SKILL.md');
  const fullSkillText = read('variants/full/SKILL.md');

  const compactSkill = analyzeText(compactSkillText);
  const fullSkill = analyzeText(fullSkillText);
  const compactFrontmatter = analyzeText(extractFrontmatter(compactSkillText));
  const fullFrontmatter = analyzeText(extractFrontmatter(fullSkillText));

  const savedPerTurn = {
    minTokens: Math.max(0, fullCore.minTokens - compactCore.minTokens),
    maxTokens: Math.max(0, fullCore.maxTokens - compactCore.maxTokens),
    charTokens: Math.max(0, fullCore.charTokens - compactCore.charTokens),
    wordTokens: Math.max(0, fullCore.wordTokens - compactCore.wordTokens)
  };

  return {
    compactCore,
    fullCore,
    compactSkill,
    fullSkill,
    compactFrontmatter,
    fullFrontmatter,
    savings: {
      perTurn: savedPerTurn,
      per20Turns: {
        minTokens: savedPerTurn.minTokens * 20,
        maxTokens: savedPerTurn.maxTokens * 20
      },
      per100Turns: {
        minTokens: savedPerTurn.minTokens * 100,
        maxTokens: savedPerTurn.maxTokens * 100
      }
    }
  };
}

function fmtRange(low, high) {
  return `~${low.toLocaleString('en-US')}-${high.toLocaleString('en-US')}`;
}

export function formatStatsTable(stats) {
  const { compactCore, fullCore, compactFrontmatter, fullFrontmatter, compactSkill, fullSkill, savings } = stats;
  const lines = [
    'Third-Angle Live Token Footprint (estimated from repo files)',
    'Estimator: range between ~1.3 tokens/word and ~4 chars/token (estimates only)',
    '----------------------------------------------------------------------------',
    'Tier & Loading Mode              Chars    Words   Est. Tokens / Turn',
    '----------------------------------------------------------------------------',
    `compact (Always-On Core)   ${String(compactCore.chars).padStart(9)} ${String(compactCore.words).padStart(8)}   ${fmtRange(compactCore.minTokens, compactCore.maxTokens)} tokens  [Default daily]`,
    `full    (Always-On Core)   ${String(fullCore.chars).padStart(9)} ${String(fullCore.words).padStart(8)}   ${fmtRange(fullCore.minTokens, fullCore.maxTokens)} tokens  [Power-user / /audit]`,
    `compact SKILL frontmatter  ${String(compactFrontmatter.chars).padStart(9)} ${String(compactFrontmatter.words).padStart(8)}   ${fmtRange(compactFrontmatter.minTokens, compactFrontmatter.maxTokens)} tokens  (lazy; full body ${fmtRange(compactSkill.minTokens, compactSkill.maxTokens)})`,
    `full    SKILL frontmatter  ${String(fullFrontmatter.chars).padStart(9)} ${String(fullFrontmatter.words).padStart(8)}   ${fmtRange(fullFrontmatter.minTokens, fullFrontmatter.maxTokens)} tokens  (lazy; full body ${fmtRange(fullSkill.minTokens, fullSkill.maxTokens)})`,
    '----------------------------------------------------------------------------',
    'Estimated Always-On Savings (choosing compact over full):',
    `  - Per prompt / turn:   ${fmtRange(savings.perTurn.minTokens, savings.perTurn.maxTokens)} tokens saved`,
    `  - Per 20-turn session: ${fmtRange(savings.per20Turns.minTokens, savings.per20Turns.maxTokens)} tokens saved`,
    `  - Per 100-turn day:    ${fmtRange(savings.per100Turns.minTokens, savings.per100Turns.maxTokens)} tokens saved`,
    '',
    'Always-on vs. Lazy-loaded:',
    '  - Core rules (CLAUDE.md, AGENTS.md, GEMINI.md, Saved Info) load on EVERY turn.',
    '  - SKILL.md only loads its YAML frontmatter until triggered, so full SKILL.md',
    '    gives you the /audit red-team mode on demand with minimal always-on cost.'
  ];
  return lines.join('\n');
}

const isMain = (() => {
  if (!process.argv[1]) return false;
  try {
    const a = fs.realpathSync(path.resolve(process.argv[1]));
    const b = fs.realpathSync(__filename);
    return process.platform === 'win32' ? a.toLowerCase() === b.toLowerCase() : a === b;
  } catch {
    return false;
  }
})();

if (isMain) {
  const stats = computeStats();
  if (process.argv.includes('--json')) {
    console.log(JSON.stringify(stats, null, 2));
  } else {
    console.log(formatStatsTable(stats));
  }
}
