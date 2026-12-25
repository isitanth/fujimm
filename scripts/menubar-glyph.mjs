// menubar-glyph.mjs: ship a menu bar glyph variant inside the app, as code.
//
//   node scripts/menubar-glyph.mjs [variant dir] [--out <swift file>]
//
//   variant dir  a folder in the file contract of
//                design/icon/carte-v2/brief/states.md (glyph/, progress/,
//                motion/, motion.json); default
//                design/icon/carte-v2/mockups/2-native
//   --out        default App/Sources/FujimmBar/Glyph/GlyphFrames.generated.swift
//
// Relative paths are taken from the current directory. Node's standard
// library only; the renderer, scripts/menubar-glyph-atlas.swift, is compiled
// into a temporary folder that is removed on exit, an interruption included.
//
// Why frames as code: the app draws template images and must not parse SVG at
// run time (research/motion.md, MR16), and SwiftPM resources are out because
// Bundle.module breaks in the hand-assembled, ad-hoc-signed .app. So every
// still, progress step and motion frame is rendered here by the bench's own
// engine at 18 px (1x) and 36 px (2x), identical cells are stored once, and
// the cells are packed into two atlas PNGs, embedded as base64 next to an
// index of the stills and animations. The app decodes them once
// (App/Sources/FujimmBar/Glyph/GlyphLibrary.swift).
//
// motion.json may carry the contract extension (states.md, amendment of 16
// December 2026): "origin" per animation (the still its default frames start
// from), "origins" (one more frame list per further origin) and "target" (the
// still a one-shot ends on). Without "origin", the contract's default origins
// below apply, which are the stills the bench plays before each event.
// "target" is checked, not obeyed: the app's state machine knows where each
// event lands (GlyphEvent.target), and a manifest that disagrees would leave
// the glyph on a still the app does not think it shows. An empty "frames" is
// the contract's "no animation, switch directly", which the app draws as a
// cut from any origin; such an event has no "origins".
//
// Fails, writing nothing, on a missing or unreadable file, a malformed
// motion.json, a path outside the variant, a viewBox other than 0 0 18 18, or
// ink other than black. Contract checks that the app's tests repeat (a
// one-shot ending on its target still, a loop starting on its state's still,
// the frame budget) are printed as warnings. The same inputs always give a
// byte-identical file.
//
// Exit status: 0 written, 2 usage or input error (an --out that cannot be
// written included), 3 tool failure, 128 + n when stopped by signal n (130
// for Ctrl-C).

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '..');
const DEFAULT_VARIANT = 'design/icon/carte-v2/mockups/2-native';
const DEFAULT_OUT = 'App/Sources/FujimmBar/Glyph/GlyphFrames.generated.swift';
const HELPER = path.join(here, 'menubar-glyph-atlas.swift');

// The contract's states, in its order of urgency's table (states.md).
const STATES = ['no-card', 'not-mounted', 'checking', 'to-back-up', 'copying', 'copied', 'empty', 'incomplete', 'error'];
const PROGRESS = Array.from({ length: 11 }, (_, i) => `copying@p${String(i * 10).padStart(3, '0')}`);
const REDUCE_MOTION = ['instant', 'crossfade', 'none'];
// The default origins of the contract extension, for a motion.json written
// before it: the stills the bench shows before each event.
const DEFAULT_ORIGINS = {
  'insert': 'no-card',
  'check-loop': 'checking',
  'copy-start': 'to-back-up',
  'done': 'copying@p100',
  'incomplete': 'copying@p100',
  'error': 'copying@p040',
  'stop': 'copying@p030',
  'unmount': 'copied',
  'mount': 'not-mounted',
  'eject': 'copied',
};
const MAX_ONE_SHOT = 30; // MR19
const MAX_LOOP = 50;
const COLUMNS = 16;
const SIZES = [18, 36];

function die(message, status = 2) {
  console.error(`menubar-glyph: ${message}`);
  process.exit(status);
}
const warnings = [];
const warn = (message) => warnings.push(message);

// Node's default for these signals ends the process without the 'exit' event,
// which is what removes the temporary folder: end through process.exit
// instead. A tool runs in a process group of its own, so the terminal's
// Ctrl-C reaches it only through here, and gets SIGINT whatever the script
// got: the Swift driver runs each compiler job in a group of its own and
// stops them on SIGINT only, and a job that outlived it would write into the
// folder after it is removed. The script ends once the tool's group is gone.
const SIGNALS = ['SIGINT', 'SIGTERM', 'SIGHUP'];
let child = null;
let stopping = false;
for (const signal of SIGNALS) {
  process.on(signal, () => {
    const status = 128 + os.constants.signals[signal];
    if (!child || stopping) process.exit(status);
    stopping = true;
    const group = child.pid;
    try {
      process.kill(-group, 'SIGINT');
    } catch {
      process.exit(status);
    }
    const deadline = Date.now() + 5000;
    const poll = () => {
      try {
        process.kill(-group, 0);
      } catch {
        process.exit(status);
      }
      if (Date.now() > deadline) process.exit(status);
      setTimeout(poll, 20);
    };
    poll();
  });
}

/// Runs a tool on the terminal's output and waits for it without blocking,
/// so a signal is handled while it runs; its own temporary files go in
/// `tmpDir`. Resolves with how it ended, or never once interrupted (the
/// signal handler ends the script).
function run(file, args, tmpDir) {
  return new Promise((resolve) => {
    child = spawn(file, args, {
      stdio: ['ignore', 'inherit', 'inherit'],
      detached: true,
      env: { ...process.env, TMPDIR: tmpDir + path.sep },
    });
    child.on('error', (error) => {
      child = null;
      resolve({ error });
    });
    child.on('exit', (status, signal) => {
      child = null;
      if (!stopping) resolve({ status, signal });
    });
  });
}

/// A tool stopped by one of these signals from elsewhere ends the script the
/// same way, not as a tool failure.
function endIfInterrupted(result) {
  if (SIGNALS.includes(result.signal)) process.exit(128 + os.constants.signals[result.signal]);
}

// MARK: Arguments

let variantArg = null;
let outArg = null;
{
  const argv = process.argv.slice(2);
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--out') {
      if (i + 1 >= argv.length) die('--out needs a file');
      outArg = argv[++i];
    } else if (a === '-h' || a === '--help') {
      console.log('usage: node scripts/menubar-glyph.mjs [variant dir] [--out <swift file>]');
      process.exit(0);
    } else if (a.startsWith('-')) {
      die(`unknown option ${a}\nusage: node scripts/menubar-glyph.mjs [variant dir] [--out <swift file>]`);
    } else if (variantArg === null) {
      variantArg = a;
    } else {
      die(`one variant dir only (got ${variantArg} and ${a})`);
    }
  }
}
const variantDir = variantArg ? path.resolve(variantArg) : path.join(repo, DEFAULT_VARIANT);
const outFile = outArg ? path.resolve(outArg) : path.join(repo, DEFAULT_OUT);
for (const [what, p] of [['the variant dir', variantDir], ['--out', outFile]]) {
  // The header names both paths in a comment, which a line break would end.
  if (/[\u0000-\u001f\u007f]/.test(p)) die(`${what} ${JSON.stringify(p)} has a control character`);
}
if (fs.existsSync(outFile) && fs.statSync(outFile).isDirectory()) die(`--out ${outFile} is a folder, not a file`);

/// How the header names a path: from the repository root when the path is in
/// it, absolute otherwise, so that its regenerate command, run from the
/// root, reads the same folders whichever one the generator ran in.
function shown(p) {
  const inRepo = path.relative(repo, p);
  if (inRepo === '') return '.';
  if (inRepo !== '..' && !inRepo.startsWith(`..${path.sep}`) && !path.isAbsolute(inRepo)) return inRepo.split(path.sep).join('/');
  return p;
}

/// A word for a POSIX shell: as it is when nothing in it needs quoting,
/// otherwise in single quotes.
const shellWord = (s) => (/^[A-Za-z0-9@%+=:,.\/_-]+$/.test(s) ? s : `'${s.replace(/'/g, `'\\''`)}'`);

// MARK: motion.json

const inputs = new Map(); // path relative to the variant -> content
function read(rel) {
  if (inputs.has(rel)) return inputs.get(rel);
  if (typeof rel !== 'string' || rel === '' || path.isAbsolute(rel) || rel.includes('\\') || rel.split('/').includes('..')) {
    die(`${JSON.stringify(rel)}: not a path inside the variant`);
  }
  const file = path.join(variantDir, rel);
  let data;
  try {
    data = fs.readFileSync(file);
  } catch (e) {
    die(`missing file: ${file} (${e.code || e.message})`);
  }
  inputs.set(rel, data);
  return data;
}

if (!fs.existsSync(variantDir) || !fs.statSync(variantDir).isDirectory()) die(`no variant dir at ${variantDir}`);
let manifest;
try {
  manifest = JSON.parse(read('motion.json').toString('utf8'));
} catch (e) {
  die(`motion.json is not JSON: ${e.message}`);
}
if (!manifest || typeof manifest !== 'object' || Array.isArray(manifest)) die('motion.json: not an object');
const fps = manifest.fps;
if (!Number.isInteger(fps) || fps <= 0) die(`motion.json: fps is ${JSON.stringify(fps)}, not a positive integer`);
if (!manifest.animations || typeof manifest.animations !== 'object' || Array.isArray(manifest.animations)) {
  die('motion.json: no "animations" object');
}
if (Object.keys(manifest.animations).length === 0) die('motion.json: "animations" is empty');

function originKeyOK(key) {
  if (STATES.includes(key)) return true;
  const m = /^copying@p(\d{3})$/.exec(key);
  return !!m && Number(m[1]) % 10 === 0 && Number(m[1]) <= 100;
}
const stillFile = (key) => (key.startsWith('copying@p') ? `progress/${key.slice('copying@'.length)}.svg` : `glyph/${key}.svg`);
function frameList(name, what, list) {
  if (!Array.isArray(list)) die(`motion.json: ${name}.${what} is not a list`);
  for (const rel of list) {
    if (typeof rel !== 'string' || !rel.endsWith('.svg')) die(`motion.json: ${name}.${what} lists ${JSON.stringify(rel)}, not an SVG path`);
  }
  return list;
}

const events = [];
for (const [name, a] of Object.entries(manifest.animations)) {
  if (!/^[a-z0-9-]+$/.test(name)) die(`motion.json: animation name ${JSON.stringify(name)} is not lower-case letters, digits and hyphens`);
  if (!a || typeof a !== 'object') die(`motion.json: ${name} is not an object`);
  if (typeof a.loop !== 'boolean') die(`motion.json: ${name}.loop is not true or false`);
  if (!REDUCE_MOTION.includes(a.reduceMotion)) die(`motion.json: ${name}.reduceMotion is ${JSON.stringify(a.reduceMotion)}, not one of ${REDUCE_MOTION.join(', ')}`);
  const frames = frameList(name, 'frames', a.frames);
  let from, to, origin, target;
  if (a.loop) {
    if (!STATES.includes(a.state)) die(`motion.json: loop ${name} has state ${JSON.stringify(a.state)}, not a state of the contract`);
    from = to = target = a.state;
    origin = a.origin ?? a.state;
    // A loop's first frame is its state's still: it starts from nowhere else.
    if (origin !== a.state) die(`motion.json: loop ${name} has origin ${JSON.stringify(origin)}; a loop starts on its state, ${a.state}`);
    if (a.origins && Object.keys(a.origins).length) die(`motion.json: loop ${name} has "origins"; a loop has one frame list`);
    if (a.target !== undefined && a.target !== a.state) die(`motion.json: loop ${name} has target ${JSON.stringify(a.target)}; a loop rests on its state, ${a.state}`);
  } else {
    if (a.from !== '*' && !STATES.includes(a.from)) die(`motion.json: ${name}.from is ${JSON.stringify(a.from)}, not "*" or a state`);
    if (!STATES.includes(a.to)) die(`motion.json: ${name}.to is ${JSON.stringify(a.to)}, not a state`);
    from = a.from;
    to = a.to;
    // A copy starts at 0 %: copy-start ends on that progress step, not on the
    // 50 % still that stands for copying alone.
    target = to === 'copying' ? 'copying@p000' : to;
    if (a.target !== undefined && a.target !== target) {
      die(`motion.json: ${name}.target is ${JSON.stringify(a.target)}; the contract's target for to ${JSON.stringify(to)} is ${target}`);
    }
    origin = a.origin ?? DEFAULT_ORIGINS[name] ?? (from !== '*' && from !== 'copying' ? from : null);
    if (origin === null) die(`motion.json: ${name} has no "origin", and its from (${from}) names no single still`);
    if (!originKeyOK(origin)) die(`motion.json: ${name}.origin is ${JSON.stringify(origin)}, not a state or copying@pNNN (NNN a multiple of 10 up to 100)`);
    if (from !== '*' && origin !== from && !(from === 'copying' && origin.startsWith('copying@'))) {
      warn(`${name}: origin ${origin} is not its from (${from})`);
    }
  }
  const lists = [{ origin, frames }];
  if (a.origins !== undefined) {
    if (!a.origins || typeof a.origins !== 'object' || Array.isArray(a.origins)) die(`motion.json: ${name}.origins is not an object`);
    for (const [key, list] of Object.entries(a.origins)) {
      if (!originKeyOK(key)) die(`motion.json: ${name}.origins has key ${JSON.stringify(key)}, not a state or copying@pNNN (NNN a multiple of 10 up to 100)`);
      if (key === origin) die(`motion.json: ${name}.origins repeats the default origin ${key}`);
      frameList(name, `origins.${key}`, list);
      if (list.length === 0) die(`motion.json: ${name}.origins.${key} is empty; leave the origin out for no animation`);
      lists.push({ origin: key, frames: list });
    }
  }
  if (frames.length === 0 && lists.length > 1) {
    die(`motion.json: ${name} has an empty "frames" (no animation, switch directly) and "origins"; leave "origins" out`);
  }
  for (const l of lists) {
    const max = a.loop ? MAX_LOOP : MAX_ONE_SHOT;
    if (l.frames.length > max) warn(`${name} from ${l.origin}: ${l.frames.length} frames, over the budget of ${max} (MR19)`);
  }
  events.push({ name, loop: a.loop, from, to, origin, target, reduceMotion: a.reduceMotion, lists });
}

// MARK: Render

const stillKeys = [...STATES, ...PROGRESS];
const order = [];
const seen = new Set();
const want = (rel) => {
  read(rel);
  if (!seen.has(rel)) {
    seen.add(rel);
    order.push(rel);
  }
};
for (const key of stillKeys) want(stillFile(key));
for (const e of events) for (const l of e.lists) l.frames.forEach(want);

for (const rel of order) {
  const text = inputs.get(rel).toString('utf8');
  const m = /viewBox\s*=\s*["']([^"']*)["']/.exec(text);
  const viewBox = m ? m[1].trim().split(/[\s,]+/).join(' ') : 'none';
  if (viewBox !== '0 0 18 18') die(`${rel}: viewBox is "${viewBox}", the contract says "0 0 18 18"`);
}

let tmp;
try {
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'menubar-glyph-'));
} catch (e) {
  die(`cannot make a temporary folder in ${os.tmpdir()} (${e.code || e.message})`, 3);
}
process.on('exit', () => fs.rmSync(tmp, { recursive: true, force: true }));
const binary = path.join(tmp, 'menubar-glyph-atlas');
const compiled = await run('xcrun', ['swiftc', '-module-cache-path', path.join(tmp, 'mc'), '-o', binary, HELPER], tmp);
endIfInterrupted(compiled);
if (compiled.error || compiled.status !== 0) die(`cannot compile ${HELPER}`, 3);
const listFile = path.join(tmp, 'list.txt');
const coverageFile = path.join(tmp, 'coverage.bin');
fs.writeFileSync(listFile, order.map((rel) => path.join(variantDir, rel)).join('\n') + '\n');
const rendered = await run(binary, [listFile, coverageFile], tmp);
endIfInterrupted(rendered);
if (rendered.error || rendered.status !== 0) die('rendering failed (see above)', rendered.status === 2 ? 2 : 3);
let coverage;
try {
  coverage = fs.readFileSync(coverageFile);
} catch (e) {
  die(`the renderer wrote no ${coverageFile} (${e.code || e.message})`, 3);
}
const perFile = SIZES.reduce((n, px) => n + px * px, 0);
if (coverage.length !== order.length * perFile) die(`the renderer wrote ${coverage.length} bytes, expected ${order.length * perFile}`, 3);

// Identical renders share a cell: last frames equal to their still, a held
// frame listed twice, the loop's first frame.
const cells = []; // [{ 18: Buffer, 36: Buffer }]
const cellOf = new Map(); // rel -> cell index
const cellByContent = new Map();
order.forEach((rel, i) => {
  const chunk = coverage.subarray(i * perFile, (i + 1) * perFile);
  const content = chunk.toString('base64');
  if (!cellByContent.has(content)) {
    cellByContent.set(content, cells.length);
    cells.push({ 18: chunk.subarray(0, 18 * 18), 36: chunk.subarray(18 * 18) });
  }
  cellOf.set(rel, cellByContent.get(content));
});

// Contract checks the app's tests repeat; here so a new export shows them first.
const differing = (a, b) => {
  let n = 0;
  for (const px of SIZES) for (let i = 0; i < px * px; i++) if (cells[a][px][i] !== cells[b][px][i]) n++;
  return n;
};
for (const e of events) {
  const still = cellOf.get(stillFile(e.target));
  for (const l of e.lists) {
    if (l.frames.length === 0) continue;
    const frame = cellOf.get(e.loop ? l.frames[0] : l.frames.at(-1));
    if (frame !== still) {
      warn(e.loop
        ? `${e.name}: its first frame is not the ${e.target} still (${differing(frame, still)} pixels differ at 1x and 2x)`
        : `${e.name} from ${l.origin}: its last frame is not the ${e.target} still (${differing(frame, still)} pixels differ at 1x and 2x)`);
    }
  }
}

// MARK: Atlases

const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const head = Buffer.alloc(8);
  head.writeUInt32BE(data.length, 0);
  head.write(type, 4, 'ascii');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([head.subarray(4), data])), 0);
  return Buffer.concat([head, data, crc]);
}
const rows = Math.max(1, Math.ceil(cells.length / COLUMNS));
/// 8-bit grey and alpha, grey always 0: black ink on transparent, so the
/// atlas opens as what it is in any viewer, and only alpha carries data.
function atlas(px) {
  const width = COLUMNS * px;
  const height = rows * px;
  const stride = 1 + width * 2;
  const raw = Buffer.alloc(stride * height); // filter 0 and grey 0 everywhere
  cells.forEach((cell, index) => {
    const x0 = (index % COLUMNS) * px;
    const y0 = Math.floor(index / COLUMNS) * px;
    for (let y = 0; y < px; y++) {
      for (let x = 0; x < px; x++) raw[(y0 + y) * stride + 1 + (x0 + x) * 2 + 1] = cell[px][y * px + x];
    }
  });
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 4; // grey and alpha
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
const atlases = Object.fromEntries(SIZES.map((px) => [px, atlas(px)]));

// MARK: Swift

const digest = crypto.createHash('sha256');
for (const rel of [...inputs.keys()].sort()) {
  digest.update(rel + '\0' + crypto.createHash('sha256').update(inputs.get(rel)).digest('hex') + '\n');
}
const svgCount = [...inputs.keys()].filter((rel) => rel.endsWith('.svg')).length;
const frameCount = events.reduce((n, e) => n + e.lists.reduce((m, l) => m + l.frames.length, 0), 0);
const listCount = events.reduce((n, e) => n + e.lists.length, 0);
const v = manifest.variant && typeof manifest.variant === 'object' ? manifest.variant : {};
const variantName = [v.name, v.id].filter((s) => typeof s === 'string' && s).join(', ').replace(/\s+/g, ' ');
const shownVariant = shown(variantDir);
const regenerate = ['node scripts/menubar-glyph.mjs', shellWord(shownVariant)]
  .concat(outFile === path.join(repo, DEFAULT_OUT) ? [] : ['--out', shellWord(shown(outFile))]).join(' ');

/// A Swift string literal. Only the backslash and the double quote need an
/// escape; control characters are refused above, and any other character,
/// accented or not, is valid in Swift source.
const q = (s) => `"${s.replace(/[\\"]/g, (c) => `\\${c}`)}"`;
const wrapInts = (list, indent) => {
  if (list.length === 0) return '[]';
  const lines = [];
  for (let i = 0; i < list.length; i += 20) lines.push(list.slice(i, i + 20).join(', '));
  return lines.length === 1 ? `[${lines[0]}]` : `[\n${lines.map((l) => indent + '    ' + l).join(',\n')},\n${indent}]`;
};
const base64Block = (buf) => {
  const s = buf.toString('base64');
  const lines = [];
  for (let i = 0; i < s.length; i += 100) lines.push('        ' + s.slice(i, i + 100));
  return `"""\n${lines.join('\n')}\n        """`;
};

const swift = [];
swift.push(
  '// GlyphFrames.generated.swift: GENERATED, do not edit.',
  '//',
  '// Written by scripts/menubar-glyph.mjs from the menu bar glyph variant',
  `// ${shownVariant}${variantName ? ` (${variantName})` : ''}.`,
  `// Inputs: motion.json and ${svgCount} SVG files; sha256 ${digest.digest('hex')}`,
  '// (of each input\'s path and sha256, sorted by path).',
  `// Contents: ${stillKeys.length} stills, ${events.length} animations (${listCount} frame lists, ${frameCount} frames),`,
  `// ${cells.length} distinct cells, each rendered at 18 and 36 px by CoreSVG through NSImage`,
  '// (scripts/menubar-glyph-atlas.swift), the motion bench\'s engine.',
  '//',
  '// Regenerate from the repository root, then run `swift test` in App/:',
  `//   ${regenerate}`,
  '',
  '/// The menu bar glyph as data: an index of the stills and animations of',
  '/// motion.json, and every frame as a cell of two atlases. GlyphLibrary turns',
  '/// cells into template images; nothing here is read at run time but these',
  '/// constants (no SVG, no resource bundle).',
  'enum GlyphFrames {',
  '    /// One animation of motion.json.',
  '    struct Event: Sendable {',
  '        let loop: Bool',
  '        /// motion.json\'s from ("*" for any state) and to; a loop\'s state for both.',
  '        let from: String',
  '        let to: String',
  '        /// The still the default frame list starts from (the frame before its first).',
  '        let origin: String',
  '        /// The still the last frame renders as; a loop\'s state, which is its first frame.',
  '        let target: String',
  '        /// instant, crossfade or none.',
  '        let reduceMotion: String',
  '        /// The origins that have a frame list, the default first.',
  '        let origins: [String]',
  '        /// The cells of each origin\'s frames, in the order of `origins`.',
  '        let cells: [[Int]]',
  '    }',
  '',
  `    static let variant = ${q(shownVariant)}`,
  `    static let fps = ${fps}`,
  '    /// Cell i sits at column i % columns, row i / columns, in both atlases.',
  `    static let columns = ${COLUMNS}`,
  `    static let cellCount = ${cells.length}`,
  '',
  '    /// Every still: the states, then copying at each 10 % step.',
  '    static let stillKeys: [String] = [',
  ...stillKeys.map((k) => `        ${q(k)},`),
  '    ]',
  '    static let stills: [String: Int] = [',
  ...stillKeys.map((k) => `        ${q(k)}: ${cellOf.get(stillFile(k))},`),
  '    ]',
  '',
  '    /// The animations, in motion.json\'s order.',
  '    static let eventNames: [String] = [',
  ...events.map((e) => `        ${q(e.name)},`),
  '    ]',
  '    static let events: [String: Event] = [',
);
for (const e of events) {
  const lists = e.lists.map((l) => '                ' + wrapInts(l.frames.map((rel) => cellOf.get(rel)), '                '));
  swift.push(
    `        ${q(e.name)}: Event(`,
    `            loop: ${e.loop}, from: ${q(e.from)}, to: ${q(e.to)},`,
    `            origin: ${q(e.origin)}, target: ${q(e.target)}, reduceMotion: ${q(e.reduceMotion)},`,
    `            origins: [${e.lists.map((l) => q(l.origin)).join(', ')}],`,
    '            cells: [',
    ...lists.map((l) => l + ','),
    '            ]',
    '        ),',
  );
}
swift.push(
  '    ]',
  '',
  `    /// PNG, ${COLUMNS} x ${rows} cells of 18 x 18 px, 8-bit grey and alpha (grey always 0).`,
  `    static let atlas1x = ${base64Block(atlases[18])}`,
  '',
  `    /// PNG, ${COLUMNS} x ${rows} cells of 36 x 36 px, 8-bit grey and alpha (grey always 0).`,
  `    static let atlas2x = ${base64Block(atlases[36])}`,
  '}',
  '',
);

// Two turns of the event loop: a signal that came during the work above ends
// the script here, before anything is written.
for (let i = 0; i < 2; i++) await new Promise((resolve) => setImmediate(resolve));
try {
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, swift.join('\n'));
} catch (e) {
  die(`cannot write ${outFile} (${e.code || e.message})`);
}
const kb = (n) => `${(n / 1024).toFixed(1)} KB`;
console.log(`${shownVariant}: ${stillKeys.length} stills, ${events.length} animations, ${listCount} frame lists, ${frameCount} frames`);
console.log(`${order.length} SVG files rendered at 18 and 36 px, ${cells.length} distinct cells`);
console.log(`atlases ${kb(atlases[18].length)} (1x) and ${kb(atlases[36].length)} (2x); wrote ${shown(outFile)} (${kb(fs.statSync(outFile).size)})`);
for (const w of warnings) console.error(`warning: ${w}`);
