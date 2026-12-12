// SPDX-License-Identifier: Apache-2.0
// Windows host shim for om-emu (Linux-first). om-emu turns module URLs into paths with
// `new URL(...).pathname`, which on Windows gives "/C:/Users/Caleb%20Smith/..." and breaks
// on drive letters and spaces. When om-emu's own code reads a file: URL's .pathname, this
// returns a usable Windows path ("C:/Users/Caleb Smith/..."); Node's internals keep the
// standard value. om-emu's files are untouched; load it only for om-emu runs:
//
//   $env:NODE_OPTIONS = "--import=file:///C:/path/to/repo/tools/om-emu-winpath.mjs"   (PowerShell)
//   export NODE_OPTIONS="--import=file:///C:/path/to/repo/tools/om-emu-winpath.mjs"   (Git Bash)
//
// (spaces in that URL written as %20). See docs/TECHNICAL.md "Running om-emu on Windows".
const d = Object.getOwnPropertyDescriptor(URL.prototype, 'pathname');
Object.defineProperty(URL.prototype, 'pathname', {
  configurable: true, enumerable: d.enumerable, set: d.set,
  get() {
    const p = d.get.call(this);
    if (this.protocol !== 'file:') return p;
    const lim = Error.stackTraceLimit; Error.stackTraceLimit = 2;
    const caller = (new Error().stack.split('\n')[2] || '');
    Error.stackTraceLimit = lim;
    if (caller.includes('node:') || !caller.includes('om-emu')) return p;
    return decodeURIComponent(p).replace(/^\/([A-Za-z]:)/, '$1');
  },
});
