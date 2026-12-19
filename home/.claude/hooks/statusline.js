#!/usr/bin/env node
// Statusline: folder · git branch · model · context (tokens + %)
// Context shows tokens used out of the auto-compact window, matching
// /context (100% == autocompaction), until the next compaction resets it.

const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

let input = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', chunk => (input += chunk));
process.stdin.on('end', () => {
  try {
    const data = JSON.parse(input);

    const dir = data.workspace?.current_dir || data.cwd || process.cwd();
    const model = data.model?.display_name || 'Claude';
    const modelId = data.model?.id || '';
    const costUsd = data.cost?.total_cost_usd;

    // --- current folder ---
    const folder = path.basename(dir) || dir;

    // --- git branch (if any) ---
    let branch = '';
    try {
      const b = execSync('git rev-parse --abbrev-ref HEAD 2>/dev/null', {
        cwd: dir,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim();
      if (b) branch = b;
    } catch (e) {}

    // --- context usage, measured the way /context measures it ---
    // Claude Code's used_percentage is relative to the auto-compact window
    // (e.g. 400k with autoCompactWindow "auto"), not the model's full
    // window (context_window_size, e.g. 1M). 100% == compaction point.
    const cw = data.context_window || {};
    const cu = cw.current_usage;
    let usedTokens = cu && typeof cu === 'object' ? sumInput(cu) : null;
    let pct = typeof cw.used_percentage === 'number' ? cw.used_percentage : null;
    let limit = null;

    if (pct != null && usedTokens != null && pct >= 10) {
      // Work the window back out from the rounded percentage.
      limit = deriveWindow(usedTokens, pct);
    } else if (pct == null) {
      // Older Claude Code: fall back to the full model window.
      limit = Number(cw.context_window_size) || guessWindow(data.model);
      if (usedTokens == null) usedTokens = usageFromTranscript(data.transcript_path);
      if (usedTokens != null) pct = Math.round((usedTokens / limit) * 100);
    }

    // --- build context segment ---
    let ctx = '';
    if (pct != null) {
      pct = Math.max(0, Math.min(100, Math.round(pct)));
      const filled = Math.floor(pct / 10);
      const bar = '█'.repeat(filled) + '░'.repeat(10 - filled);

      let color;
      if (pct < 50) color = '\x1b[32m';                // green
      else if (pct < 70) color = '\x1b[33m';           // yellow
      else if (pct < 85) color = '\x1b[38;5;208m';     // orange
      else color = '\x1b[5;31m';                        // blinking red

      const skull = pct >= 85 ? '💀 ' : '';
      let tok = '';
      if (usedTokens != null) {
        tok = fmtTokens(usedTokens) + (limit ? '/' + fmtTokens(limit) : '') + ' ';
      }
      ctx = `${color}${skull}${bar} ${tok}${pct}%\x1b[0m`;
    }

    // --- assemble ---
    const parts = [];
    parts.push(`\x1b[1;36m ${folder}\x1b[0m`);            // folder (cyan, bold)
    if (branch) parts.push(`\x1b[35m ${branch}\x1b[0m`);  // branch (magenta)
    parts.push(`\x1b[2m${model}\x1b[0m`);                        // model (dim)
    if (typeof costUsd === 'number') {                           // session cost (green)
      parts.push(`\x1b[32m$${costUsd.toFixed(2)}\x1b[0m`);
    }
    if (ctx) parts.push(ctx);                                    // context

    process.stdout.write(parts.join('  \x1b[2m│\x1b[0m  '));
  } catch (e) {
    // Silent fail keeps the prompt usable.
  }
});

function sumInput(u) {
  return (
    (u.input_tokens || 0) +
    (u.cache_creation_input_tokens || 0) +
    (u.cache_read_input_tokens || 0)
  );
}

function fmtTokens(n) {
  if (n >= 1_000_000) return +(n / 1_000_000).toFixed(2) + 'M';
  if (n >= 1000) return +(n / 1000).toFixed(1) + 'k';
  return String(n);
}

// used_percentage is rounded, so the window lies in a range; pick the
// roundest number in it (100k, then 50k, 10k) so 400k reads as 400k.
function deriveWindow(used, pct) {
  const lo = (used * 100) / (pct + 0.5);
  const hi = (used * 100) / (pct - 0.5);
  for (const step of [100_000, 50_000, 10_000]) {
    const c = Math.ceil(lo / step) * step;
    if (c <= hi) return c;
  }
  return Math.round((used * 100) / pct / 1000) * 1000;
}

// Fallback when Claude Code does not report the window size.
function guessWindow(model) {
  const id = `${model?.id || ''} ${model?.display_name || ''}`;
  return /\[1m\]|\b1m\b/i.test(id) ? 1_000_000 : 200_000;
}

// Fallback: latest usage in the transcript, but nothing from before the
// most recent compaction (that context is gone).
function usageFromTranscript(tp) {
  if (!tp || !fs.existsSync(tp)) return null;
  try {
    const lines = fs.readFileSync(tp, 'utf8').trim().split('\n');
    for (let i = lines.length - 1; i >= 0; i--) {
      let o;
      try { o = JSON.parse(lines[i]); } catch (e) { continue; }
      if (o?.type === 'system' && o?.subtype === 'compact_boundary') return 0;
      const u = o?.message?.usage;
      if (u) return sumInput(u);
    }
  } catch (e) {}
  return null;
}
