// Explicit planning commands only. Normal workspace tools never load this file.
const { spawnSync } = require('node:child_process');
const { existsSync } = require('node:fs');
const { join, resolve } = require('node:path');

const root = resolve(__dirname, '../..');
const settings = require('../../workspace.json').openspec;
const [command, ...args] = process.argv.slice(2);

function fail(message) {
  console.error(message);
  process.exit(1);
}

if (settings?.enabled !== true) fail('OpenSpec is disabled in workspace.json.');
const id = settings.storeId;
if (typeof id !== 'string' || !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(id)) {
  fail('Set openspec.storeId to a lowercase kebab-case ID in workspace.json.');
}

const commands = ['list', 'show', 'context', 'new', 'instructions', 'status', 'validate', 'archive'];
if (command !== 'setup' && !commands.includes(command)) {
  fail(`Use node ./integrations/openspec <setup|${commands.join('|')}> [options].`);
}
if (args.some(arg => arg === '--' || arg === '--store' || arg.startsWith('--store='))) {
  fail('This workspace selects its store through openspec.storeId.');
}

const version = require('./package.json').devDependencies['@fission-ai/openspec'];
const pkg = join(__dirname, 'node_modules/@fission-ai/openspec');
const manifest = join(pkg, 'package.json');
if (!existsSync(manifest) || require(manifest).version !== version) {
  fail(`OpenSpec ${version} required. Run npm ci --prefix integrations/openspec --ignore-scripts.`);
}
const cli = join(pkg, require(manifest).bin.openspec);
const local = join(root, '.artifacts/openspec');

function run(argv, quiet = false) {
  const result = spawnSync(process.execPath, [cli, ...argv], {
    cwd: root,
    env: {
      ...process.env,
      XDG_CONFIG_HOME: join(local, 'config'),
      XDG_DATA_HOME: join(local, 'data'),
      OPENSPEC_TELEMETRY: '0',
      OPENSPEC_NO_UPDATE_CHECK: '1'
    },
    stdio: quiet ? ['ignore', 'pipe', 'inherit'] : 'inherit'
  });
  if (result.error) fail(result.error.message);
  if (result.status !== 0) {
    if (quiet && result.stdout.length) process.stderr.write(result.stdout);
    process.exit(result.status ?? 1);
  }
}

const store = join(root, 'planning');
if (command === 'setup') {
  if (args.length || existsSync(store)) fail('Setup takes no arguments and requires a new planning/ directory.');
  run(['store', 'setup', id, '--path', store, '--no-init-git', '--json'], true);
  console.log(`Created ${id} in planning/. Review and commit planning/ with workspace.json.`);
} else {
  if (!existsSync(join(store, '.openspec-store/store.yaml'))) {
    fail('Missing planning store. Pull the workspace or use setup to create a new store.');
  }
  // Verify the identity and checkout before every operation, even after a branch switch.
  run(['store', 'register', store, '--id', id, '--json'], true);
  run([command, ...args, '--store', id]);
}
