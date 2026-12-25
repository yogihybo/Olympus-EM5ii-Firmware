// SPDX-License-Identifier: Apache-2.0
import { build, identify, looksOk, zip } from './builder.mjs';
const $ = (id) => document.getElementById(id), have = {};
const paint = () => new Promise((r) => setTimeout(r, 30));                 // let a new text show before the work starts
let recipe, busy = false, link;

function say(id, text, cls = '') { $(id).textContent = text; $(id).className = cls; }
function ready() {
  const ok = recipe && have.em5ii && have.penf;
  $('build').disabled = busy || !ok; $('choose').disabled = busy || !recipe;
  return ok;
}

async function take(files) {
  if (busy || !recipe) return;
  busy = true; ready(); say('message', '');
  const wrong = [];
  for (const f of files) {
    say('result', `Checking ${f.name}…`); await paint();
    const sizes = Object.values(recipe.inputs).map((w) => w.size);
    let key = null, bytes = null;
    try {
      if (sizes.includes(f.size) || f.size <= 8192) {
        bytes = new Uint8Array(await f.arrayBuffer());
        key = f.size <= 8192 ? (looksOk(bytes) ? 'looks' : null) : await identify(recipe, bytes);
      }
    } catch { wrong.push(`${f.name} could not be read.`); continue; }
    if (!key) { wrong.push(`${f.name} isn't one of the files needed here. The firmware files have to be the exact official 4.1 and 3.1 versions.`); continue; }
    have[key] = bytes;
    const li = document.querySelector(`[data-key=${key}]`);
    li.className = 'ok'; li.querySelector('.state').textContent = key === 'looks' ? `Added: ${f.name}` : `The official file: ${f.name}`;
  }
  busy = false;
  say('message', wrong.join(' '));
  say('result', ready() ? 'Ready to build.' : 'Choose the two firmware files first.');
}

async function make() {
  if (busy || !ready()) return;
  busy = true; ready(); say('result', 'Building and checking…'); await paint();
  try {
    const { update, restore } = await build(recipe, have.em5ii, have.penf), none = new Uint8Array(0);
    const files = [['SD card/', none], ['SD card/DCOLYMP/', none], ['SD card/DCOLYMP/E1184100.BIN', update], ['SD card/E118MOD/', none], ['restore/', none], ['restore/E1184100.BIN', restore]];
    if (have.looks) files.splice(4, 0, ['SD card/E118MOD/LOOKS.BIN', have.looks]);
    if (link) URL.revokeObjectURL(link.href);
    link = document.createElement('a');
    link.href = URL.createObjectURL(new Blob(zip(files), { type: 'application/zip' }));
    link.download = `E-M5II custom firmware ${recipe.version}.zip`;
    link.click();
    say('result', `Done: ${link.download}. The update matches the camera-tested build (${recipe.update_sha256.slice(0, 16)}…).${have.looks ? '' : ' It has no LOOKS.BIN yet: put yours in the E118MOD folder.'}`, 'good');
  } catch (e) { say('result', `${e.message} Nothing was made.`, 'bad'); }
  busy = false; ready();
}

$('choose').addEventListener('click', () => $('pick').click());
$('pick').addEventListener('change', async (e) => { await take([...e.target.files]); e.target.value = ''; });
$('build').addEventListener('click', make);
for (const t of ['dragover', 'dragleave', 'drop']) document.addEventListener(t, (e) => { e.preventDefault(); document.body.classList.toggle('drop', t === 'dragover'); if (t === 'drop') take([...e.dataTransfer.files]); });
ready();
try {
  const r = await fetch('recipe.json');
  if (!r.ok) throw new Error();
  recipe = await r.json();
  $('version').textContent = `Version ${recipe.version}.`;
} catch { say('message', 'The page could not load its patch file. Reload the page to try again.'); }
ready();
