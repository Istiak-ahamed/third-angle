#!/usr/bin/env node
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import readline from 'node:readline/promises';
import { fileURLToPath } from 'node:url';
import { computeStats, formatStatsTable } from '../scripts/token-stats.mjs';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, '..');

const START_MARKER = '<!-- third-angle:start -->';
const END_MARKER = '<!-- third-angle:end -->';
const VALID_TIERS = new Set(['compact', 'full']);
const VALID_SCOPES = new Set(['user', 'project']);
const VALID_AGENTS = new Set(['all', 'claude', 'codex', 'agy', 'gemini', 'print']);

function printHelp() {
  console.log(`third-angle installer CLI

Usage:
  npx third-angle [options]
  node bin/third-angle.mjs [options]

Options:
  --tier <compact|full>        Rule tier (compact = default daily; full = power-user + /audit)
  --agent <list>               Target platform(s): all, claude, codex, agy, gemini, print
                               Comma-separated values allowed (e.g. --agent claude,codex)
  --scope <user|project>       Install globally for user (default) or inside current directory
  --dry-run                    Preview exact file operations without modifying anything
  --uninstall                  Surgically remove third-angle markers and skill files
  --tokens                     Show live computed token counts and exit
  -h, --help                   Show this help text

Examples:
  npx third-angle
  npx third-angle --tier compact --agent all --scope user
  npx third-angle --tier full --agent claude,agy --scope project
  npx third-angle --uninstall --agent all --scope user
`);
}

function parseArgs(argv) {
  const opts = {
    tier: null,
    agent: null,
    scope: 'user',
    scopeProvided: false,
    dryRun: false,
    uninstall: false,
    tokens: false,
    help: false
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '-h' || arg === '--help') {
      opts.help = true;
    } else if (arg === '--dry-run') {
      opts.dryRun = true;
    } else if (arg === '--uninstall') {
      opts.uninstall = true;
    } else if (arg === '--tokens') {
      opts.tokens = true;
    } else if (arg === '--tier' && argv[i + 1]) {
      opts.tier = argv[++i].toLowerCase();
    } else if (arg.startsWith('--tier=')) {
      opts.tier = arg.slice('--tier='.length).toLowerCase();
    } else if (arg === '--agent' && argv[i + 1]) {
      opts.agent = argv[++i].toLowerCase();
    } else if (arg.startsWith('--agent=')) {
      opts.agent = arg.slice('--agent='.length).toLowerCase();
    } else if (arg === '--scope' && argv[i + 1]) {
      opts.scope = argv[++i].toLowerCase();
      opts.scopeProvided = true;
    } else if (arg.startsWith('--scope=')) {
      opts.scope = arg.slice('--scope='.length).toLowerCase();
      opts.scopeProvided = true;
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return opts;
}

function expandAgents(rawAgent) {
  const parts = rawAgent.split(',').map((s) => s.trim()).filter(Boolean);
  if (parts.length === 0) throw new Error('At least one agent must be specified.');
  for (const p of parts) {
    if (!VALID_AGENTS.has(p)) {
      throw new Error(`Invalid --agent value "${p}". Expected: all, claude, codex, agy, gemini, print.`);
    }
  }
  if (parts.includes('all')) {
    return ['claude', 'codex', 'agy', 'gemini'];
  }
  return [...new Set(parts)];
}

function upsertMarkedBlock(filePath, content, dryRun) {
  const block = `${START_MARKER}\n${content.trim()}\n${END_MARKER}\n`;
  const exists = fs.existsSync(filePath);

  if (!exists) {
    if (dryRun) {
      console.log(`[dry-run] CREATE ${filePath} (with marked third-angle block)`);
      return;
    }
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    fs.writeFileSync(filePath, block, 'utf8');
    console.log(`[created] ${filePath}`);
    return;
  }

  const existing = fs.readFileSync(filePath, 'utf8').replace(/\r\n/g, '\n');
  const startIdx = existing.indexOf(START_MARKER);
  const endIdx = existing.indexOf(END_MARKER);

  if ((startIdx === -1) !== (endIdx === -1) || (startIdx !== -1 && endIdx < startIdx)) {
    throw new Error(`Corrupted third-angle markers in ${filePath}. Please inspect manually before re-running.`);
  }

  let updated;
  let action;
  if (startIdx !== -1) {
    const before = existing.slice(0, startIdx);
    const after = existing.slice(endIdx + END_MARKER.length).replace(/^\n/, '');
    updated = `${before}${block}${after}`;
    action = 'updated';
  } else {
    const sep = existing.endsWith('\n\n') ? '' : existing.endsWith('\n') ? '\n' : '\n\n';
    updated = `${existing}${sep}${block}`;
    action = 'appended';
  }

  if (dryRun) {
    console.log(`[dry-run] ${action.toUpperCase()} ${filePath}`);
    return;
  }
  fs.writeFileSync(filePath, updated, 'utf8');
  console.log(`[${action}] ${filePath}`);
}

function removeMarkedBlock(filePath, dryRun) {
  if (!fs.existsSync(filePath)) return;
  const existing = fs.readFileSync(filePath, 'utf8').replace(/\r\n/g, '\n');
  const startIdx = existing.indexOf(START_MARKER);
  const endIdx = existing.indexOf(END_MARKER);

  if (startIdx === -1 && endIdx === -1) {
    console.log(`[skip] No third-angle block found in ${filePath}`);
    return;
  }
  if ((startIdx === -1) !== (endIdx === -1) || endIdx < startIdx) {
    throw new Error(`Corrupted third-angle markers in ${filePath}. Please clean up manually.`);
  }

  const before = existing.slice(0, startIdx).replace(/\n+$/, '');
  const after = existing.slice(endIdx + END_MARKER.length).replace(/^\n+/, '');
  const combined = before && after ? `${before}\n\n${after}\n` : before ? `${before}\n` : after ? `${after}\n` : '';

  if (dryRun) {
    console.log(`[dry-run] REMOVE marked block from ${filePath}`);
    return;
  }
  fs.writeFileSync(filePath, combined, 'utf8');
  console.log(`[cleaned] Removed third-angle block from ${filePath}`);
}

function writeSkillFile(filePath, content, dryRun) {
  if (dryRun) {
    console.log(`[dry-run] WRITE ${filePath}`);
    return;
  }
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, content.replace(/\r\n/g, '\n'), 'utf8');
  console.log(`[installed] ${filePath}`);
}

function removeSkillFile(filePath, dryRun) {
  if (!fs.existsSync(filePath)) {
    console.log(`[skip] Not present: ${filePath}`);
    return;
  }
  if (dryRun) {
    console.log(`[dry-run] DELETE ${filePath}`);
    return;
  }
  fs.unlinkSync(filePath);
  const parent = path.dirname(filePath);
  try {
    if (fs.readdirSync(parent).length === 0) fs.rmdirSync(parent);
  } catch {
    // ignore non-empty or permission edge cases
  }
  console.log(`[removed] ${filePath}`);
}

function getTargets(agent, scope) {
  const home = os.homedir();
  const cwd = process.cwd();
  const base = scope === 'user' ? home : cwd;

  switch (agent) {
    case 'claude':
      return {
        skill: path.join(base, '.claude', 'skills', 'third-angle', 'SKILL.md'),
        core: scope === 'user' ? path.join(home, '.claude', 'CLAUDE.md') : path.join(cwd, 'CLAUDE.md')
      };
    case 'codex':
      return {
        skill: path.join(base, '.codex', 'skills', 'third-angle', 'SKILL.md'),
        core: scope === 'user' ? path.join(home, '.codex', 'AGENTS.md') : path.join(cwd, 'AGENTS.md')
      };
    case 'agy':
      return {
        skill: path.join(base, '.agents', 'skills', 'third-angle', 'SKILL.md'),
        core: scope === 'user'
          ? path.join(home, '.gemini', 'GEMINI.md')
          : path.join(cwd, '.agents', 'rules', 'third-angle.md')
      };
    case 'gemini':
      return {
        skill: path.join(base, 'third-angle-gemini-skill', 'third-angle', 'SKILL.md'),
        core: null
      };
    default:
      return { skill: null, core: null };
  }
}

async function runInteractive(opts) {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    console.log('');
    console.log(formatStatsTable(computeStats(REPO_ROOT)));
    console.log('');

    if (!opts.uninstall && !opts.tier) {
      console.log('Choose tier:');
      console.log('  1) compact  [Default daily tier: saves tokens on every turn]');
      console.log('  2) full     [Power-user tier: full protocol + /audit red-team mode]');
      const ans = (await rl.question('Tier [1]: ')).trim().toLowerCase();
      opts.tier = ans === '2' || ans === 'full' ? 'full' : 'compact';
    }

    if (!opts.agent) {
      console.log('\nChoose target platform(s):');
      console.log('  1) all      (Claude Code + Codex CLI + Antigravity + Gemini Skills bundle)');
      console.log('  2) claude   (Claude Code)');
      console.log('  3) codex    (OpenAI Codex CLI)');
      console.log('  4) agy      (Antigravity)');
      console.log('  5) gemini   (Gemini Skills folder + Saved Info snippet)');
      console.log('  6) print    (Print prompt to stdout for ChatGPT, Cursor, OpenCode, local LLMs)');
      const ans = (await rl.question('Platform [1]: ')).trim().toLowerCase();
      const map = { '': 'all', '1': 'all', '2': 'claude', '3': 'codex', '4': 'agy', '5': 'gemini', '6': 'print' };
      opts.agent = map[ans] || ans;
    }

    if (!opts.scopeProvided && opts.agent !== 'print') {
      console.log('\nInstall scope:');
      console.log('  1) user     (Global home directory config)');
      console.log('  2) project  (Current working directory)');
      const ans = (await rl.question('Scope [1]: ')).trim().toLowerCase();
      opts.scope = ans === '2' || ans === 'project' ? 'project' : 'user';
    }
  } finally {
    rl.close();
  }
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help) {
    printHelp();
    return;
  }
  if (opts.tokens) {
    console.log(formatStatsTable(computeStats(REPO_ROOT)));
    return;
  }

  const interactive = !opts.agent || (!opts.uninstall && !opts.tier);
  if (interactive) {
    if (!process.stdin.isTTY) {
      opts.tier = opts.tier || 'compact';
      opts.agent = opts.agent || 'all';
    } else {
      await runInteractive(opts);
    }
  }

  if (!opts.uninstall && !VALID_TIERS.has(opts.tier)) {
    throw new Error(`Invalid --tier "${opts.tier}". Expected "compact" or "full".`);
  }
  if (!VALID_SCOPES.has(opts.scope)) {
    throw new Error(`Invalid --scope "${opts.scope}". Expected "user" or "project".`);
  }

  const agents = expandAgents(opts.agent);
  const tier = opts.tier || 'compact';
  const coreRule = fs.readFileSync(path.join(REPO_ROOT, 'variants', tier, 'CORE_RULE.md'), 'utf8');
  const skillDoc = fs.readFileSync(path.join(REPO_ROOT, 'variants', tier, 'SKILL.md'), 'utf8');

  if (agents.includes('print')) {
    console.log(coreRule.trim());
    return;
  }

  console.log(`\nMode: ${opts.uninstall ? 'UNINSTALL' : `INSTALL (${tier})`} | Scope: ${opts.scope} | Targets: ${agents.join(', ')}${opts.dryRun ? ' | DRY-RUN' : ''}\n`);

  for (const agent of agents) {
    const targets = getTargets(agent, opts.scope);
    if (opts.uninstall) {
      if (targets.core) removeMarkedBlock(targets.core, opts.dryRun);
      if (targets.skill) removeSkillFile(targets.skill, opts.dryRun);
    } else {
      if (targets.core) upsertMarkedBlock(targets.core, coreRule, opts.dryRun);
      if (targets.skill) writeSkillFile(targets.skill, skillDoc, opts.dryRun);
      if (agent === 'gemini') {
        console.log('\n--- Gemini Saved Info Snippet (copy and paste into Gemini -> Settings -> Saved Info) ---');
        console.log(coreRule.trim());
        console.log('--- End Gemini Saved Info Snippet ---');
        console.log(`Upload folder created at: ${path.dirname(targets.skill)}\n`);
      }
    }
  }

  console.log(opts.dryRun ? '\nDry run complete. No files were changed.' : '\nDone.');
}

main().catch((err) => {
  console.error(`Error: ${err.message}`);
  process.exit(1);
});
