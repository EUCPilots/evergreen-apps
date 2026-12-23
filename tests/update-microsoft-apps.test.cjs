const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');

const workflow = fs.readFileSync(
    path.join(__dirname, '../.github/workflows/update-microsoft-apps.yml'), 'utf8'
);

function stepScript(name) {
    const marker = `      - name: ${name}\n`;
    const start = workflow.indexOf(marker);
    assert.notEqual(start, -1, `Missing step: ${name}`);
    const remainder = workflow.slice(start + marker.length);
    const next = remainder.indexOf('\n      - name:');
    const step = next === -1 ? remainder : remainder.slice(0, next);
    const run = step.indexOf('        run: |\n');
    assert.notEqual(run, -1, `Missing script: ${name}`);
    const lines = step.slice(run + '        run: |\n'.length).split('\n');
    const indent = lines.find(line => line.trim()).match(/^ */)[0].length;
    return lines.map(line => line.slice(indent)).join('\n');
}

function command(cwd, executable, args, env = {}) {
    const result = spawnSync(executable, args, {
        cwd, encoding: 'utf8', env: { ...process.env, ...env }
    });
    assert.equal(result.status, 0, `${executable}: ${result.stderr || result.stdout}`);
    return result.stdout.trim();
}

test('SSMS and FSLogix updaters read their sources and manifests from JSON', t => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'microsoft-config-test-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    fs.mkdirSync(path.join(dir, '.github'));
    fs.mkdirSync(path.join(dir, 'Manifests'));
    fs.writeFileSync(path.join(dir, 'requests.py'), `
import json, os
def get(url, timeout):
    class Response:
        content = json.loads(os.environ["SOURCE_VERSIONS"])[url].encode()
        def raise_for_status(self): pass
    return Response()
`);
    fs.writeFileSync(path.join(dir, 'bs4.py'), `
class BeautifulSoup:
    def __init__(self, content, parser): self.version = content.decode()
    def find(self, name): return self
    def get_text(self, *args, **kwargs): return self.version
`);
    const configPath = path.join(dir, '.github/microsoft-static-apps.json');
    const config = {
        SSMS: {
            first: { url: 'https://example.test/first', manifest: 'Manifests/first.json' },
            second: { url: 'https://example.test/second', manifest: 'Manifests/second.json' }
        },
        FSLogix: {
            custom: { url: 'https://example.test/fslogix', manifest: 'Manifests/fslogix.json' }
        }
    };
    fs.writeFileSync(configPath, JSON.stringify(config));
    for (const name of ['first', 'second', 'fslogix']) {
        fs.writeFileSync(path.join(dir, `Manifests/${name}.json`),
            JSON.stringify({ Get: { Download: { Version: '0.0.0' } } }));
    }
    const env = {
        PYTHONPATH: dir,
        SOURCE_VERSIONS: JSON.stringify({
            'https://example.test/first': '22.1.2',
            'https://example.test/second': '21.3.4',
            'https://example.test/fslogix': '3.26.126.19110'
        })
    };
    const steps = [
        ['SSMS', 'Parse SSMS version pages and update JSON'],
        ['FSLogix', 'Parse FSLogix version page and update JSON']
    ];
    for (const [, name] of steps) {
        command(dir, 'bash', ['-e', '-o', 'pipefail', '-c', stepScript(name)], env);
    }
    for (const [name, version] of [
        ['first', '22.1.2'], ['second', '21.3.4'], ['fslogix', '3.26.126.19110']
    ]) {
        const manifest = JSON.parse(fs.readFileSync(path.join(dir, `Manifests/${name}.json`), 'utf8'));
        assert.equal(manifest.Get.Download.Version, version);
    }
    for (const [key, name] of steps) {
        fs.writeFileSync(configPath, JSON.stringify({ ...config, [key]: {} }));
        const result = spawnSync('bash', ['-e', '-o', 'pipefail', '-c', stepScript(name)], {
            cwd: dir, encoding: 'utf8', env: { ...process.env, ...env }
        });
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, /configuration must be a non-empty object/);
    }
});

test('SQL driver updaters use configured page URLs, link texts and manifest paths', t => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'microsoft-sql-test-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    fs.mkdirSync(path.join(dir, '.github'));
    fs.mkdirSync(path.join(dir, 'Manifests'));
    fs.writeFileSync(path.join(dir, 'requests.py'), `
import json, os
def get(url, timeout):
    class Response:
        content = json.dumps(json.loads(os.environ["SOURCE_PAGES"])[url]).encode()
        def raise_for_status(self): pass
    return Response()
`);
    fs.writeFileSync(path.join(dir, 'bs4.py'), `
import json
class Link:
    def __init__(self, text, href): self.text, self.href = text, href
    def get_text(self, **kwargs): return self.text
    def get(self, name, default): return self.href
class BeautifulSoup:
    def __init__(self, content, parser): self.links = json.loads(content)
    def get_text(self): return "Release number: 12.34.56.7"
    def find_all(self, *args, **kwargs): return [Link(*link) for link in self.links]
`);
    const configPath = path.join(dir, '.github/microsoft-sql-drivers.json');
    const config = {
        OLEDB: {
            url: 'https://example.test/ole', json_file_path: 'Manifests/custom-ole.json',
            target_texts: ['ole64', 'ole86']
        },
        ODBC: {
            url: 'https://example.test/odbc', json_file_path: 'Manifests/custom-odbc.json',
            target_texts: ['odbc64', 'odbc86', 'odbcarm']
        }
    };
    fs.writeFileSync(configPath, JSON.stringify(config));
    const drivers = [
        ['OLEDB', 'Parse Microsoft OLE DB Driver page and update JSON'],
        ['ODBC', 'Parse Microsoft ODBC Driver page and update JSON']
    ];
    const pages = {};
    for (const [key] of drivers) {
        fs.writeFileSync(path.join(dir, config[key].json_file_path),
            JSON.stringify({ Get: { Download: { Version: '0.0.0', Uri: [] } } }));
        pages[config[key].url] = config[key].target_texts
            .map((text, index) => [text, `https://go.microsoft.com/fwlink/?linkid=${index + 1}`])
            .reverse();
    }
    const env = { PYTHONPATH: dir, SOURCE_PAGES: JSON.stringify(pages) };
    for (const [key, name] of drivers) {
        command(dir, 'bash', ['-e', '-o', 'pipefail', '-c', stepScript(name)], env);
        const download = JSON.parse(fs.readFileSync(
            path.join(dir, config[key].json_file_path), 'utf8'
        )).Get.Download;
        assert.equal(download.Version, '12.34.56.7');
        assert.deepEqual(download.Uri, config[key].target_texts
            .map((_, index) => `https://go.microsoft.com/fwlink/?linkid=${index + 1}`));

        fs.writeFileSync(configPath, JSON.stringify({
            ...config, [key]: { ...config[key], target_texts: [] }
        }));
        const result = spawnSync('bash', ['-e', '-o', 'pipefail', '-c', stepScript(name)], {
            cwd: dir, encoding: 'utf8', env: { ...process.env, ...env }
        });
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, /target_texts must contain/);
        fs.writeFileSync(configPath, JSON.stringify({
            ...config, [key]: { ...config[key], json_file_path: '' }
        }));
        const invalidPath = spawnSync('bash', ['-e', '-o', 'pipefail', '-c', stepScript(name)], {
            cwd: dir, encoding: 'utf8', env: { ...process.env, ...env }
        });
        assert.notEqual(invalidPath.status, 0);
        assert.match(invalidPath.stderr, /json_file_path must be a non-empty string/);
        fs.writeFileSync(configPath, JSON.stringify(config));
    }
});

test('reuses one update branch and retains pending updates across runs', t => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'microsoft-apps-test-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const remote = path.join(dir, 'remote.git');
    const seed = path.join(dir, 'seed');
    const first = path.join(dir, 'first');
    const second = path.join(dir, 'second');
    command(dir, 'git', ['init', '--bare', remote]);
    command(dir, 'git', ['init', '-b', 'main', seed]);
    command(seed, 'git', ['config', 'user.name', 'Test']);
    command(seed, 'git', ['config', 'user.email', 'test@example.com']);
    fs.mkdirSync(path.join(seed, 'Manifests'));
    fs.writeFileSync(path.join(seed, 'Manifests/first.json'), '{"version":1}\n');
    fs.writeFileSync(path.join(seed, 'Manifests/second.json'), '{"version":1}\n');
    command(seed, 'git', ['add', '.']);
    command(seed, 'git', ['commit', '-m', 'Initial']);
    command(seed, 'git', ['remote', 'add', 'origin', remote]);
    command(seed, 'git', ['push', '-u', 'origin', 'main']);
    command(dir, 'git', ['--git-dir', remote, 'symbolic-ref', 'HEAD', 'refs/heads/main']);

    const env = { BRANCH_NAME: 'update-microsoft-apps', GITHUB_OUTPUT: path.join(dir, 'output') };
    const prepare = stepScript('Prepare update branch');
    const publish = stepScript('Commit and push changes');

    command(dir, 'git', ['clone', remote, first]);
    command(first, 'bash', ['-e', '-o', 'pipefail', '-c', prepare], env);
    command(first, 'bash', ['-e', '-o', 'pipefail', '-c', publish], env);
    assert.match(fs.readFileSync(env.GITHUB_OUTPUT, 'utf8'), /changes_detected=false/);
    fs.writeFileSync(env.GITHUB_OUTPUT, '');
    fs.writeFileSync(path.join(first, 'Manifests/first.json'), '{"version":2}\n');
    command(first, 'bash', ['-e', '-o', 'pipefail', '-c', publish], env);
    assert.match(fs.readFileSync(env.GITHUB_OUTPUT, 'utf8'), /changes_detected=true/);

    fs.writeFileSync(path.join(seed, 'unrelated.txt'), 'new on main\n');
    command(seed, 'git', ['add', 'unrelated.txt']);
    command(seed, 'git', ['commit', '-m', 'Advance main']);
    command(seed, 'git', ['push']);

    command(dir, 'git', ['clone', remote, second]);
    command(second, 'bash', ['-e', '-o', 'pipefail', '-c', prepare], env);
    assert.equal(fs.readFileSync(path.join(second, 'Manifests/first.json'), 'utf8'), '{"version":2}\n');
    assert.equal(fs.readFileSync(path.join(second, 'unrelated.txt'), 'utf8'), 'new on main\n');
    fs.writeFileSync(path.join(second, 'Manifests/second.json'), '{"version":2}\n');
    command(second, 'bash', ['-e', '-o', 'pipefail', '-c', publish], env);
    assert.equal(command(seed, 'git', ['--git-dir', remote, 'show',
        'update-microsoft-apps:Manifests/first.json']), '{"version":2}');
    assert.equal(command(seed, 'git', ['--git-dir', remote, 'show',
        'update-microsoft-apps:Manifests/second.json']), '{"version":2}');

    fs.writeFileSync(env.GITHUB_OUTPUT, '');
    command(second, 'bash', ['-e', '-o', 'pipefail', '-c', publish], env);
    assert.match(fs.readFileSync(env.GITHUB_OUTPUT, 'utf8'), /changes_detected=true/);
});

test('reuses an open pull request and propagates creation failures', t => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'microsoft-pr-test-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const gh = path.join(dir, 'gh');
    fs.writeFileSync(gh, `#!/bin/bash
echo "$*" >> "$GH_LOG"
if [ "$1 $2" = "pr list" ]; then
  echo "$EXISTING_PR"
else
  exit "$CREATE_STATUS"
fi
`, { mode: 0o755 });
    const log = path.join(dir, 'gh.log');
    const env = {
        PATH: `${dir}:${process.env.PATH}`, GH_LOG: log, BRANCH_NAME: 'update-microsoft-apps',
        EXISTING_PR: '42', CREATE_STATUS: '0'
    };
    const script = stepScript('Create Pull Request');
    command(dir, 'bash', ['-e', '-o', 'pipefail', '-c', script], env);
    assert.doesNotMatch(fs.readFileSync(log, 'utf8'), /pr create/);

    command(dir, 'bash', ['-e', '-o', 'pipefail', '-c', script], { ...env, EXISTING_PR: '' });
    assert.match(fs.readFileSync(log, 'utf8'), /pr create/);
    fs.writeFileSync(log, '');
    const failed = spawnSync('bash', ['-e', '-o', 'pipefail', '-c', script], {
        cwd: dir, encoding: 'utf8', env: { ...process.env, ...env, EXISTING_PR: '', CREATE_STATUS: '1' }
    });
    assert.notEqual(failed.status, 0);
    assert.match(fs.readFileSync(log, 'utf8'), /pr create/);
});
