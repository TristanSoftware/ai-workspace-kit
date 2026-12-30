const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const { tmpdir } = require('node:os');
const { join, resolve } = require('node:path');
const { test } = require('node:test');

const source = resolve(__dirname, '../integrations/openspec');
const modules = join(source, 'node_modules');
const enabled = { enabled: true, storeId: 'test-team' };

function fixture(t) {
  const root = fs.mkdtempSync(join(tmpdir(), 'workspace with spaces '));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const cli = join(root, 'integrations/openspec');
  fs.mkdirSync(cli, { recursive: true });
  for (const file of ['index.js', 'package.json']) {
    fs.copyFileSync(join(source, file), join(cli, file));
  }
  function configure(openspec) {
    fs.writeFileSync(join(root, 'workspace.json'), JSON.stringify({ version: 2, openspec, applications: [] }));
  }
  function run(cwd, ...args) {
    return spawnSync(process.execPath, [cli, ...args], { cwd, encoding: 'utf8' });
  }
  return { root, cli, configure, run };
}

test('missing or disabled settings and a missing or stale CLI fail before setup', t => {
  const { root, cli, configure, run } = fixture(t);
  for (const settings of [undefined, { enabled: false }, { enabled: 'true' }]) {
    configure(settings);
    assert.match(run(root, 'setup').stderr, /disabled/);
  }
  configure({ ...enabled, storeId: '../outside' });
  assert.match(run(root, 'setup').stderr, /storeId/);
  configure(enabled);
  assert.match(run(root, 'setup').stderr, /npm ci/);
  const stale = join(cli, 'node_modules/@fission-ai/openspec');
  fs.mkdirSync(stale, { recursive: true });
  fs.writeFileSync(join(stale, 'package.json'), '{"version":"0.0.1"}');
  assert.match(run(root, 'setup').stderr, /npm ci/);
  assert.ok(!fs.existsSync(join(root, 'planning')));
  assert.ok(!fs.existsSync(join(root, '.artifacts')));
});

test('two independent applications share one store only on request', {
  skip: !fs.existsSync(modules) && 'Restore the optional OpenSpec lockfile first'
}, t => {
  const { root, cli, configure, run } = fixture(t);
  configure(enabled);
  fs.symlinkSync(modules, join(cli, 'node_modules'), 'junction');
  const api = join(root, 'apps/api');
  const portal = join(root, 'apps/portal');
  for (const repo of [root, api, portal]) execFileSync('git', ['init', '-q', repo]);
  // An application may already use its own OpenSpec project.
  fs.mkdirSync(join(portal, 'openspec/specs'), { recursive: true });
  fs.writeFileSync(join(portal, 'openspec/config.yaml'), 'schema: spec-driven\n');
  const status = repo => execFileSync('git', ['-C', repo, 'status', '--porcelain'], { encoding: 'utf8' });
  const before = status(portal);

  assert.notEqual(run(api, 'list').status, 0);
  const setup = run(root, 'setup');
  assert.equal(setup.status, 0, setup.stderr);
  assert.notEqual(run(root, 'setup').status, 0);
  assert.ok(!fs.existsSync(join(root, 'planning/.git')));
  // A fresh clone has no local registration.
  fs.renameSync(join(root, '.artifacts'), join(root, 'first-machine'));
  const create = run(api, 'new', 'change', 'document-visibility', '--json');
  assert.equal(create.status, 0, create.stderr);
  assert.equal(JSON.parse(create.stdout).root.source, 'store');
  const list = run(portal, 'list', '--json');
  assert.equal(list.status, 0, list.stderr);
  const { root: target, changes } = JSON.parse(list.stdout);
  assert.equal(target.store_id, enabled.storeId);
  assert.equal(changes[0].name, 'document-visibility');
  assert.ok(fs.existsSync(join(root, 'planning/openspec/changes/document-visibility/.openspec.yaml')));
  assert.ok(fs.existsSync(join(root, '.artifacts/openspec/data/openspec/stores/registry.yaml')));
  assert.equal(status(api), '');
  assert.equal(status(portal), before);
  assert.deepEqual(fs.readdirSync(join(portal, 'openspec')).sort(), ['config.yaml', 'specs']);
  assert.equal(fs.readFileSync(join(portal, 'openspec/config.yaml'), 'utf8'), 'schema: spec-driven\n');
  assert.notEqual(run(portal, 'list', '--store=another-client').status, 0);
  configure({ ...enabled, storeId: 'another-client' });
  assert.notEqual(run(api, 'new', 'change', 'wrong-store').status, 0);
  assert.ok(!fs.existsSync(join(root, 'planning/openspec/changes/wrong-store')));
  configure({ ...enabled, enabled: false });
  assert.match(run(api, 'list').stderr, /disabled/);
  assert.ok(fs.existsSync(join(root, 'planning/openspec/changes/document-visibility/.openspec.yaml')));
});
