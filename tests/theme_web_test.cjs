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
    const dataset = {}, properties = new Map();
    const context = vm.createContext({
        document: { documentElement: { dataset, style: { setProperty(k,v) { properties.set(k,v); } } } },
        localStorage: {
            getItem(key) { if (blocked) throw Error('blocked'); return storage.get(key) ?? null; },
            setItem(key, value) { if (blocked) throw Error('blocked'); storage.set(key, value); }
        }
    });
    vm.runInContext(source + '\napplyButtonTheme(loadButtonTheme());', context);
    return { dataset, properties, run: code => vm.runInContext(code, context) };
}
let f = fixture();
assert.equal(f.dataset.buttonTheme, 'ocean');
for (const name of ['red','orange','yellow','green','blue','indigo','violet','slate', 'midnight', 'frost', 'ocean']) {
    assert.equal(f.run(`saveButtonTheme(${JSON.stringify(name)})`), true);
    assert.equal(storage.get(key), name);
    f = fixture(); // A new document restores the saved preference.
    assert.equal(f.dataset.buttonTheme, name);
}
for (const invalid of ['unknown', 'constructor', '__proto__', 'toString', '#FFF', '#FFFFFF; background:red', '#123456\n']) {
    storage.set(key, invalid);
    f = fixture();
    assert.equal(f.dataset.buttonTheme, 'ocean');
    f.run(`saveButtonTheme(${JSON.stringify(invalid)})`);
    assert.equal(storage.get(key), 'ocean');
}
for (const [color, foreground] of [['#FFFFFF','#000000'],['#000000','#ffffff'],['#FFFF00','#000000'],['#1A2B3C','#ffffff']]) {
    assert.equal(f.run(`saveButtonTheme(${JSON.stringify(color)})`), true);
    f = fixture();
    assert.equal(f.dataset.buttonTheme, color.toLowerCase());
    assert.equal(f.properties.get('--button-bg'), color.toLowerCase());
    assert.equal(f.properties.get('--button-text'), foreground);
}
// Sample the RGB cube, including colors around the black/white switch point.
assert.equal(f.run(`(() => {
    function lum(hex) { return [1,3,5].map((i,j) => { const x = parseInt(hex.slice(i,i+2),16)/255; return (x<=.04045?x/12.92:((x+.055)/1.055)**2.4)*[.2126,.7152,.0722][j]; }).reduce((a,b)=>a+b,0); }
    for(let r=0;r<=255;r+=15)for(let g=0;g<=255;g+=15)for(let b=0;b<=255;b+=15){
        const hex='#'+[r,g,b].map(x=>x.toString(16).padStart(2,'0')).join('');
        const a=lum(hex), c=lum(buttonTextColor(hex));
        if((Math.max(a,c)+.05)/(Math.min(a,c)+.05)<4.5)return false;
    }
    return true;
})()`), true);
blocked = true;
f = fixture();
assert.equal(f.dataset.buttonTheme, 'ocean');
assert.equal(f.run('saveButtonTheme("frost")'), false);
assert.equal(f.dataset.buttonTheme, 'frost');
console.log('PASS: eleven presets, custom colors, contrast, reload persistence, invalid stored values, blocked storage');
