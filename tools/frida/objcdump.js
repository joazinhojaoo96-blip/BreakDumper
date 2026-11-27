/*
 * objcdump.js — BreakDumper Frida sidecar
 *
 * Dumps every live Objective-C class in ANY hooked process (SpringBoard,
 * a target app, a system daemon) regardless of iOS version. Useful when the
 * on-device BreakDumper app can only see its own process runtime.
 *
 * Usage:
 *   frida -U -f com.apple.springboard -l objcdump.js --no-pause
 *   frida -U -n <ProcessName> -l objcdump.js
 *
 * Filter with an env var:
 *   FRIDA_DUMP_FILTER=SpringBoard frida -U -n SpringBoard -l objcdump.js
 */

'use strict';

function classImagePath(cls) {
  try {
    return Module.findBaseAddress(cls.$className)
      ? (Process.findModuleByAddress(cls.$className) || {}).path || null
      : null;
  } catch (e) {
    return null;
  }
}

function dumpOne(name) {
  const cls = ObjC.classes[name];
  if (!cls) return null;

  const out = {
    name: name,
    superclass: cls.$superClass ? cls.$superClass.$className : null,
    protocols: [],
    ivars: [],
    properties: [],
    instanceMethods: [],
    classMethods: []
  };

  try {
    if (cls.$protocols) out.protocols = Object.keys(cls.$protocols);
  } catch (e) {}

  try {
    if (cls.$ownIvars) {
      for (const iv of cls.$ownIvars) {
        out.ivars.push({ name: iv[0], typeEncoding: iv[1] });
      }
    }
  } catch (e) {}

  try {
    const methods = cls.$ownMethods || [];
    for (const sel of methods) {
      const isClass = sel.indexOf('+ ') === 0;
      let types = '';
      try {
        const m = isClass
          ? cls[sel.replace('+ ', '')]
          : cls[sel.replace('- ', '')];
        if (m && m.types) types = m.types;
      } catch (e) {}
      const entry = {
        selector: sel.replace(/^[+-] /, ''),
        typeEncoding: types
      };
      (isClass ? out.classMethods : out.instanceMethods).push(entry);
    }
  } catch (e) {}

  return out;
}

function dumpAll(filter) {
  const names = Object.keys(ObjC.classes)
    .filter(n => !filter || n.toLowerCase().indexOf(filter.toLowerCase()) >= 0)
    .sort();

  const result = [];
  for (const n of names) {
    try {
      const d = dumpOne(n);
      if (d) result.push(d);
    } catch (e) {}
  }
  return result;
}

function writeFile(path, text) {
  const f = new File(path, 'w');
  f.write(text);
  f.close();
}

const filter = (Process.env.FRIDA_DUMP_FILTER || '').trim();
const moduleName = (Process.enumerateModules()[0] || {}).name || 'process';
const data = dumpAll(filter);
const path = '/tmp/breakdumper_' + moduleName + '_' + Date.now() + '.json';

writeFile(path, JSON.stringify(data, null, 2));
console.log('[+] ' + data.length + ' classes -> ' + path);
