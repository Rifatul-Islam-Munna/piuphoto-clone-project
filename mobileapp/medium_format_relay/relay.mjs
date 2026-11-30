#!/usr/bin/env node
// Optional host-side relay for Hasselblad Phocus / Phase One Capture One.
// The existing AirPix mobile FTP receiver remains the sole upload-queue owner.
// No USB, SDK, camera setting, source deletion, or backend access occurs here.
import { spawn, spawnSync } from 'node:child_process';
import { promises as fs } from 'node:fs';
import { isIPv4 } from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';

const formats = {
  hasselblad: new Set(['3fr', 'fff', 'jpg', 'jpeg', 'tif', 'tiff', 'heic', 'heif', 'hif']),
  'phase-one': new Set(['iiq', 'jpg', 'jpeg', 'tif', 'tiff']),
};
const maxBytes = 1024 ** 3;
const stableMs = 2000;
const retryMs = 4000;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let stopping = false;
let activeCurl;

function localAddress(host) {
  if (!isIPv4(host)) return false;
  const [a, b] = host.split('.').map(Number);
  return a === 10 || a === 127 || (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) || (a === 169 && b === 254);
}

function credential(value) {
  return typeof value === 'string' && /^[!-~]{1,64}$/.test(value);
}

function signature(stat) {
  return [stat.ino, stat.size, stat.mtimeMs, stat.ctimeMs].join(':');
}

async function snapshot(folder, extensions) {
  const files = new Map();
  for (const entry of await fs.readdir(folder, { withFileTypes: true })) {
    if (!entry.isFile() || entry.name.startsWith('.') ||
        /[\x00-\x1f\x7f]/.test(entry.name) ||
        !extensions.has(path.extname(entry.name).slice(1).toLowerCase())) continue;
    try {
      const file = path.join(folder, entry.name);
      const stat = await fs.lstat(file);
      if (stat.isFile() && !stat.isSymbolicLink()) {
        files.set(entry.name, { file, stat, stamp: signature(stat) });
      }
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
  }
  return files;
}

function curlConfig(value) {
  return '"' + value.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
}

function upload(file, name, size, config) {
  // No credentials in argv or output. Ignore user curlrc/proxy settings.
  const url = 'ftp://' + config.host + ':' + config.port + '/' + encodeURIComponent(name);
  return new Promise((resolve, reject) => {
    const child = spawn(config.curl, [
      '-q', '--config', '-', '--silent', '--show-error', '--noproxy', '*',
      '--connect-timeout', '10', '--max-time', '300', '--ftp-method', 'nocwd',
      '--ftp-pasv', '--ftp-skip-pasv-ip', '--quote', 'ALLO ' + size,
      '--upload-file', file, '--write-out', '%{response_code}', url,
    ], { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    activeCurl = child;
    let response = '';
    let error = '';
    child.stdout.on('data', (chunk) => { response = (response + chunk).slice(-32); });
    child.stderr.on('data', (chunk) => { error = (error + chunk).slice(-1000); });
    child.stdin.on('error', () => {}); // Spawn/exit result below owns failures.
    child.once('error', reject);
    child.once('close', (code) => {
      if (activeCurl === child) activeCurl = undefined;
      if (code === 0 && response.trim() === '226') resolve();
      else reject(new Error('FTP transfer was not acknowledged (curl=' + code +
        ', FTP=' + response.trim() + '). ' + error.trim()));
    });
    child.stdin.end('user = ' + curlConfig(config.user + ':' + config.password) + '\n');
  });
}

async function transfer(name, item, config) {
  // Copy to private temporary storage after the export stabilizes. Never
  // upload a file while the capture software is still extending it.
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'airpix-medium-format-'));
  try {
    const staged = path.join(dir, 'photo');
    const before = await fs.lstat(item.file);
    if (!before.isFile() || before.isSymbolicLink() || signature(before) !== item.stamp) return false;
    await fs.copyFile(item.file, staged);
    const after = await fs.lstat(item.file);
    const copy = await fs.stat(staged);
    if (signature(after) !== item.stamp || copy.size !== item.stat.size || stopping) return false;
    await upload(staged, name, copy.size, config);
    return true;
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
}

async function main() {
  const { values } = parseArgs({ options: {
    brand: { type: 'string' },
    folder: { type: 'string' },
    host: { type: 'string' },
    port: { type: 'string' },
    user: { type: 'string' },
    'include-existing': { type: 'boolean' },
    once: { type: 'boolean' },
    help: { type: 'boolean' },
  } });
  if (values.help) {
    console.log('node medium_format_relay/relay.mjs --brand hasselblad|phase-one --folder <capture folder> --host <phone LAN IPv4> --port <FTP port> --user <FTP user> [--include-existing] [--once]');
    console.log('Set AIRPIX_FTP_PASSWORD to the password displayed by AirPix. Use trusted local networking only.');
    return;
  }
  const extensions = Object.hasOwn(formats, values.brand) ? formats[values.brand] : null;
  const port = Number(values.port);
  const password = process.env.AIRPIX_FTP_PASSWORD;
  if (!extensions || !values.folder || !values.host || !localAddress(values.host) ||
      !Number.isInteger(port) || port < 1 || port > 65535 ||
      !credential(values.user) || values.user.includes(':') || !credential(password)) {
    throw new Error('Provide valid brand, folder, local IPv4, FTP port, user and AIRPIX_FTP_PASSWORD. Use --help.');
  }
  const folder = await fs.realpath(values.folder);
  if (!(await fs.stat(folder)).isDirectory()) throw new Error('Capture folder is not a directory.');
  const curl = process.platform === 'win32' ? 'curl.exe' : 'curl';
  const check = spawnSync(curl, ['-q', '--version'], { windowsHide: true, encoding: 'utf8' });
  if (check.status !== 0 || !check.stdout?.includes('ftp')) throw new Error('Install curl with FTP support.');
  const config = { host: values.host, port, user: values.user, password, curl };
  // Credentials are used only by the configured local transfer; never log them.
  const done = new Map();
  const waiting = new Map();
  if (!values['include-existing']) {
    for (const [name, item] of await snapshot(folder, extensions)) done.set(name, item.stamp);
  }
  console.log('Watching ' + folder + ' for ' + values.brand + ' captures. ' +
    (values['include-existing'] ? 'Existing files included.' : 'Existing files skipped.'));
  let onceFailed = false;
  const scan = async () => {
    const files = await snapshot(folder, extensions);
    for (const name of done.keys()) if (!files.has(name)) done.delete(name);
    for (const name of waiting.keys()) if (!files.has(name)) waiting.delete(name);
    for (const [name, item] of files) {
      if (stopping) break;
      if (done.get(name) === item.stamp) continue;
      let candidate = waiting.get(name);
      if (!candidate || candidate.stamp !== item.stamp) {
        candidate = { stamp: item.stamp, since: Date.now(), retry: 0 };
        waiting.set(name, candidate);
        continue;
      }
      if (Date.now() - candidate.since < stableMs || Date.now() < candidate.retry) continue;
      if (item.stat.size === 0 || item.stat.size > maxBytes) {
        if (item.stat.size > maxBytes) {
          console.error('Skipped over-limit file: ' + name);
          done.set(name, item.stamp);
          waiting.delete(name);
          onceFailed = true;
        }
        continue;
      }
      try {
        if (await transfer(name, item, config)) {
          done.set(name, item.stamp);
          waiting.delete(name);
          console.log('Delivered ' + name + ' (' + item.stat.size + ' bytes).');
        }
      } catch (error) {
        if (stopping) break;
        candidate.retry = Date.now() + retryMs;
        onceFailed = true;
        console.error('Will retry ' + name + ': ' + error.message);
      }
    }
  };
  // One upload at a time keeps memory/disk bounded for large medium-format RAWs.
  if (values.once) {
    await scan();
    await sleep(stableMs + 100);
    await scan();
    if (waiting.size || onceFailed) process.exitCode = 1;
    return;
  }
  while (!stopping) {
    await scan();
    if (!stopping) await sleep(750);
  }
}

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    stopping = true;
    activeCurl?.kill();
  });
}
main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
