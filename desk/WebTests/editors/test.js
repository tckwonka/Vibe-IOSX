// Bedient echte Web-Editoren ueber bridge.js. Vorher: npm install --ignore-scripts && npm run build. BROWSER=webkit wie in ../test.js.
const pw = require('playwright'), path = require('path'), http = require('http'), fs = require('fs');
const web = path.join(__dirname, '..', '..', 'Web'), CMD = 8, OPT = 4, SHIFT = 1;
const spots = { quill: [100, 80], cm: [540, 60], pm: [60, 220], lx: [480, 222], mo: [200, 440] };
(async () => {
  const types = { html: 'text/html', css: 'text/css', js: 'text/javascript' };
  const server = http.createServer((q, r) => {
    const f = { '/': 'index.html', '/out.js': 'out.js', '/out.css': 'out.css' }[q.url];
    if (!f) { r.statusCode = 404; return r.end(); }
    r.setHeader('content-type', types[f.split('.').pop()]); r.end(fs.readFileSync(path.join(__dirname, f)));
  }).listen(8899);
  // Die App meldet sich wie Safari am Mac, danach richten sich die Tastenkuerzel der Editoren
  const browser = await pw[process.env.BROWSER || 'chromium'].launch();
  const page = await browser.newPage({ viewport: { width: 900, height: 620 }, userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15' });
  await page.addInitScript("Object.defineProperty(navigator, 'platform', { get: () => 'MacIntel' }); window.webkit = { messageHandlers: { vd: { postMessage() {} }, vdFull: { postMessage() {} } } }");
  await page.addInitScript({ path: path.join(web, 'bridge.js') });
  const call = (f, a) => page.evaluate(([f, a]) => VD[f](a), [f, a]);
  const key = (k, m = 0, x) => call('key', { k, c: /^[a-z]$/.test(k) ? 'Key' + k.toUpperCase() : k, m, x });
  const type = async (s) => { for (const c of s) await key(c, 0, c); };
  let failed = 0, n = 0;
  for (const [id, [x, y]] of Object.entries(spots)) {
    await page.goto('http://localhost:8899/'); await page.waitForFunction('window.ready'); await page.waitForTimeout(300);
    const step = async (name, want, f) => {
      await f(); await page.waitForTimeout(80);
      const got = await page.evaluate((i) => get[i](), id), ok = got.split('|')[0] === want; n++;
      if (!ok) failed++;
      console.log(ok ? 'PASS' : 'FAIL', id, name, ok ? '' : JSON.stringify(got));
    };
    await step('klicken, tippen', 'abc de', async () => { for (const t of ['move', 'down', 'up']) await call('pointer', { t, x, y, b: 0, n: 1, m: 0 }); await type('abc de'); });
    await step('Ruecktaste', 'abc d', () => key('Backspace'));
    await step('neue Zeile', 'abc d\nzwei', async () => { await key('Enter'); await type('zwei'); });
    await step('Pfeil hoch, Ende', 'abc dX\nzwei', async () => { await key('ArrowUp'); await key('End'); await type('X'); });
    await step('markieren, ersetzen', 'abc dY\nzwei', async () => { await key('ArrowLeft', SHIFT); await type('Y'); });
    await step('Wort loeschen', 'abc \nzwei', () => key('Backspace', OPT));
    await step('einfuegen', 'abc PP\nzwei', () => call('paste', 'PP'));
    // Quill und ProseMirror fassen schnelle Schritte zusammen, Lexical hat hier keinen Verlauf
    if (id === 'cm' || id === 'mo') await step('zuruecknehmen', 'abc \nzwei', () => key('z', CMD));
    await step('alles loeschen', '', async () => { await key('a', CMD); await key('Backspace'); });
    if (id === 'cm' || id === 'mo') continue;
    await type('fett'); await key('a', CMD); await key('b', CMD); await page.waitForTimeout(80); n++;
    if (/bold|\|fett/.test(await page.evaluate((i) => get[i](), id))) console.log('PASS', id, 'fett'); else { failed++; console.log('FAIL', id, 'fett'); }
  }
  await browser.close(); server.close();
  console.log(`${n - failed} von ${n} bestanden`); if (failed) process.exitCode = 1;
})();
