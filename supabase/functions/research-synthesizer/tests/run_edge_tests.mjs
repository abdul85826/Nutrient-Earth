// Runner for committed Edge regression tests (no live network).
// Compiles the three pure Edge modules with the repo TypeScript into a temp
// dir, then executes edge_regression.test.mjs under node:test.
// Usage: node supabase/functions/research-synthesizer/tests/run_edge_tests.mjs

import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const fnDir = dirname(here);
const repoRoot = resolve(here, '../../../..');
const tscJs = join(repoRoot, 'node_modules', 'typescript', 'bin', 'tsc');
const compiledDir = mkdtempSync(join(tmpdir(), 'ne-edge-tests-'));

function cleanup(code) {
  try {
    rmSync(compiledDir, { recursive: true, force: true });
  } catch {
    // temp cleanup best-effort only
  }
  process.exit(code);
}

const sources = [
  join(fnDir, 'json_extract.ts'),
  join(fnDir, 'health_privacy_guard.ts'),
  join(fnDir, 'citation_verification.ts'),
];

// tsc may exit non-zero over .ts-extension imports in ad-hoc emit mode while
// still emitting JS (type imports elided). Success criterion = outputs exist.
const emit = spawnSync(
  process.execPath,
  [
    tscJs,
    ...sources,
    '--ignoreConfig',
    '--outDir', compiledDir,
    '--module', 'ESNext',
    '--target', 'ES2022',
    '--moduleResolution', 'bundler',
    '--skipLibCheck',
  ],
  { encoding: 'utf8' },
);
for (const name of ['json_extract.js', 'health_privacy_guard.js', 'citation_verification.js']) {
  if (!existsSync(join(compiledDir, name))) {
    console.error(`[edge-tests] FAILED to emit ${name}\n${emit.stdout || ''}${emit.stderr || ''}`);
    cleanup(1);
  }
}

const run = spawnSync(process.execPath, ['--test', join(here, 'edge_regression.test.mjs')], {
  env: { ...process.env, EDGE_COMPILED_DIR: compiledDir },
  stdio: 'inherit',
});
cleanup(run.status ?? 1);
