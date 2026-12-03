'use strict';
// Isolate the actual preference functions from the application without a server or token.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const app = fs.readFileSync(path.join(__dirname, '../backend/web/app.js'), 'utf8');
const source = app.slice(app.indexOf('const BUTTON_THEME_KEY'), app.indexOf('// Persist only unsent'));
const key = 'dayos.buttonTheme';
const storage = new Map();
let blocked = false;
function fixture() {
    const dataset = {};
    const context = vm.createContext({
        document: { documentElement: { dataset } },
        localStorage: {
            getItem(key) { if (blocked) throw Error('blocked'); return storage.get(key) ?? null; },
            setItem(key, value) { if (blocked) throw Error('blocked'); storage.set(key, value); }
        }
    });
    vm.runInContext(source + '\napplyButtonTheme(loadButtonTheme());', context);
    return { dataset, run: code => vm.runInContext(code, context) };
}
let f = fixture();
assert.equal(f.dataset.buttonTheme, 'ocean');
for (const name of ['slate', 'midnight', 'frost', 'ocean']) {
    assert.equal(f.run(`saveButtonTheme(${JSON.stringify(name)})`), true);
    assert.equal(storage.get(key), name);
    f = fixture(); // A new document restores the saved preference.
    assert.equal(f.dataset.buttonTheme, name);
}
for (const invalid of ['unknown', 'constructor', '__proto__', 'toString']) {
    storage.set(key, invalid);
    f = fixture();
    assert.equal(f.dataset.buttonTheme, 'ocean');
    f.run(`saveButtonTheme(${JSON.stringify(invalid)})`);
    assert.equal(storage.get(key), 'ocean');
}
blocked = true;
f = fixture();
assert.equal(f.dataset.buttonTheme, 'ocean');
assert.equal(f.run('saveButtonTheme("frost")'), false);
assert.equal(f.dataset.buttonTheme, 'frost');
console.log('PASS: four themes, reload persistence, invalid stored values, blocked storage');
