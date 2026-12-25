// SPDX-License-Identifier: Apache-2.0
// node web/test_builder.mjs EM5II.BIN PENF.BIN [OUT.zip] : the browser builder against the recipe's checksums, and that it refuses wrong files.
// Run tools/make_site.py first.
import fs from 'node:fs';
import { build, identify, looksOk, sha256, zip } from './builder.mjs';
const recipe = JSON.parse(fs.readFileSync(new URL('../build/site/recipe.json', import.meta.url)));
const [em, pf] = process.argv.slice(2, 4).map((p) => new Uint8Array(fs.readFileSync(p)));
let bad = 0;
const chk = (n, ok) => { bad += !ok; console.log(ok ? 'PASS' : 'FAIL', n); };
const refuses = async (f) => { try { await f(); return false; } catch { return true; } };
chk('both official files are recognised', await identify(recipe, em) === 'em5ii' && await identify(recipe, pf) === 'penf');
const { update, restore } = await build(recipe, em, pf);
chk('the update file is the tested one', await sha256(update) === recipe.update_sha256);
chk('the restore file is the stock one', await sha256(restore) === recipe.restore_sha256 && Buffer.compare(restore, em.subarray(0, restore.length)) === 0);
const one = em.slice(); one[5000] ^= 1;
chk('one wrong bit in a firmware file: refused', await identify(recipe, one) === null && await refuses(() => build(recipe, one, pf)));
chk('the two files swapped: refused', await refuses(() => build(recipe, pf, em)));
const r2 = structuredClone(recipe); r2.edits[7].new = 'ff' + r2.edits[7].new.slice(2) === r2.edits[7].new ? '00' + r2.edits[7].new.slice(2) : 'ff' + r2.edits[7].new.slice(2);
chk('one wrong byte in the recipe: refused', await refuses(() => build(r2, em, pf)));
chk('a file that is no look pack is refused', !looksOk(em.subarray(0, 2624)));
if (process.argv[4]) fs.writeFileSync(process.argv[4], Buffer.concat(zip([['SD card/', new Uint8Array(0)], ['SD card/DCOLYMP/E1184100.BIN', update], ['restore/E1184100.BIN', restore]])));
console.log(bad ? `${bad} FAILED` : 'ALL PASS');
process.exitCode = bad ? 1 : 0;
