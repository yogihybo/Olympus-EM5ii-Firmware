// SPDX-License-Identifier: Apache-2.0
// builder.mjs — em5ii_patch.py's work in the browser: check the two official files, apply the recipe, check the result.
// Nothing here talks to a server. The same code runs in node (web/test_builder.mjs).
const ORDER = [1, 3, 0, 2, 6, 4, 7, 5, 11, 10, 9, 8, 13, 14, 12, 15];     // encode/repack.py DECODE_ORDER

export const sha256 = async (b) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', b))].map((x) => x.toString(16).padStart(2, '0')).join('');
const u32 = (b, o) => new DataView(b.buffer, b.byteOffset).getUint32(o, true);
const hex = (s) => Uint8Array.from(s.match(/../g), (x) => parseInt(x, 16));

function decode(d) {
  const out = new Uint8Array(d.length);
  for (let i = 0; i < d.length; i += 16) for (let o = 0; o < 16; o++) out[i + o] = d[i + ORDER[o]] ^ 0xff;
  return out;
}

function encode(d) {
  const out = new Uint8Array(d.length);
  for (let i = 0; i < d.length; i += 16) for (let o = 0; o < 16; o++) out[i + ORDER[o]] = d[i + o] ^ 0xff;
  return out;
}

function sum32(b) {
  const v = new DataView(b.buffer, b.byteOffset, b.length);
  let s = 0;
  for (let i = 0; i < b.length; i += 4) s = (s + v.getUint32(i, true)) >>> 0;
  return s;
}

/** The file's first block, the main firmware: header, payload (decoded), trailer. */
function firstBlock(d) {
  if (d[0] !== 0x4f || d[1] !== 0x45) throw new Error('This is not an Olympus firmware file.');
  const size = u32(d, 12);
  if (!size || size % 16 || size + 64 > d.length) throw new Error('The firmware file has a damaged header.');
  const header = d.slice(0, 32), trailer = d.slice(32 + size, 64 + size), payload = decode(d.subarray(32, 32 + size));
  if ((sum32(header) + sum32(payload) + sum32(trailer)) >>> 0) throw new Error('The firmware file fails its own checksum.');
  return { header, payload, trailer };
}

function container({ header, trailer }, payload) {
  const t = trailer.slice();
  t.fill(0, 28, 32);
  new DataView(t.buffer).setUint32(28, -(sum32(header) + sum32(payload) + sum32(t)) >>> 0, true);
  const out = new Uint8Array(payload.length + 64);
  out.set(header);
  out.set(encode(payload), 32);
  out.set(t, 32 + payload.length);
  return out;
}

/** Which of the recipe's two inputs this file is: 'em5ii', 'penf' or null. Judged by its bytes, not its name. */
export async function identify(recipe, bytes) {
  const near = Object.entries(recipe.inputs).filter(([, w]) => w.size === bytes.length);
  if (!near.length) return null;
  const h = await sha256(bytes);
  return near.find(([, w]) => w.sha256 === h)?.[0] ?? null;
}

/** The update and restore files. Throws unless both, and the image, equal the camera-tested build's. */
export async function build(recipe, em5ii, penf) {
  for (const [k, b] of [['em5ii', em5ii], ['penf', penf]]) if (await identify(recipe, b) !== k) throw new Error(`${recipe.inputs[k].file} is not the official file.`);
  const block = firstBlock(em5ii), pen = firstBlock(penf).payload, stock = block.payload, base = parseInt(recipe.base, 16);
  if (await sha256(stock) !== recipe.stock_main_sha256) throw new Error('The E-M5 Mark II firmware does not match the expected stock bytes.');
  const img = stock.slice();
  for (const [from, list] of [[pen, recipe.penf_copies], [stock, recipe.stock_copies ?? []]])
    for (const c of list) { const f = parseInt(c.from, 16) - base; img.set(from.subarray(f, f + c.len), parseInt(c.to, 16) - base); }
  for (const e of recipe.edits) img.set(hex(e.new), parseInt(e.addr, 16) - base);
  if (await sha256(img) !== recipe.patched_main_sha256) throw new Error('The patched firmware does not match the tested build.');
  const update = container(block, img), restore = container(block, stock);
  if (await sha256(update) !== recipe.update_sha256 || await sha256(restore) !== recipe.restore_sha256) throw new Error('The update or restore file does not match the tested build.');
  return { update, restore };
}

const CRC = Uint32Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n; });
function crc32(b) {
  let c = 0xffffffff;
  for (let i = 0; i < b.length; i++) c = CRC[(c ^ b[i]) & 255] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

/** A plain (stored) ZIP of [name, bytes] pairs, as a list of parts for a Blob. A name ending in / is a folder. */
export function zip(files, when = new Date()) {
  const parts = [], central = [], enc = new TextEncoder();
  const time = when.getHours() << 11 | when.getMinutes() << 5 | when.getSeconds() >> 1, date = (when.getFullYear() - 1980) << 9 | (when.getMonth() + 1) << 5 | when.getDate();
  let at = 0, dirSize = 0;
  for (const [name, bytes] of files) {
    const n = enc.encode(name), crc = crc32(bytes);
    const common = (v, o) => { v.setUint16(o, 20, true); v.setUint16(o + 2, 0x800, true); v.setUint16(o + 6, time, true); v.setUint16(o + 8, date, true);
      v.setUint32(o + 10, crc, true); v.setUint32(o + 14, bytes.length, true); v.setUint32(o + 18, bytes.length, true); v.setUint16(o + 22, n.length, true); };
    const l = new Uint8Array(30 + n.length), lv = new DataView(l.buffer);
    lv.setUint32(0, 0x04034b50, true); common(lv, 4); l.set(n, 30);
    const c = new Uint8Array(46 + n.length), cv = new DataView(c.buffer);
    cv.setUint32(0, 0x02014b50, true); cv.setUint16(4, 20, true); common(cv, 6); cv.setUint32(38, name.endsWith('/') ? 16 : 0, true); cv.setUint32(42, at, true); c.set(n, 46);
    parts.push(l, bytes); central.push(c);
    at += l.length + bytes.length; dirSize += c.length;
  }
  const e = new Uint8Array(22), ev = new DataView(e.buffer);
  ev.setUint32(0, 0x06054b50, true); ev.setUint16(8, files.length, true); ev.setUint16(10, files.length, true); ev.setUint32(12, dirSize, true); ev.setUint32(16, at, true);
  return [...parts, ...central, e];
}

/** LOOKS.BIN as the Control Panel exports it? Only a first look, so a wrong file is noticed here; the camera checks it fully. */
export const looksOk = (b) => b.length >= 64 && b.length <= 8192 && String.fromCharCode(...b.subarray(0, 4)) === 'EP7B';
