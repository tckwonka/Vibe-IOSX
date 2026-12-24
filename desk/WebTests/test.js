// Prueft bridge.js in einem echten Browser. Das letzte Wort haben die Tests im Simulator.
// BROWSER=webkit nimmt die Engine des iPhones (Playwright-Build fuer Linux), sonst Chromium.
const engine = require('playwright')[process.env.BROWSER || 'chromium'], http = require('http'), fs = require('fs'), path = require('path'), assert = require('assert');
const web = path.join(__dirname, '..', 'Web');
(async () => {
  const serve = (port) => http.createServer((q, s) => { s.setHeader('content-type', 'text/html'); s.end(fs.readFileSync(path.join(__dirname, q.url.startsWith('/inner') ? 'inner.html' : 'page.html'), 'utf8').replace('INNER', 'http://localhost:8792/inner')); }).listen(port);
  const servers = [serve(8791), serve(8792)];
  const browser = await engine.launch(), page = await browser.newPage({ viewport: { width: 900, height: 600 } });
  const posts = []; page.on('console', (m) => m.text().startsWith('POST') && posts.push(JSON.parse(m.text().slice(4))));
  page.on('pageerror', (e) => { console.log('Seitenfehler', e.message); process.exitCode = 1; });
  await page.addInitScript("window.webkit={messageHandlers:{vd:{postMessage:m=>console.log('POST'+JSON.stringify(m))},vdFull:{postMessage(){}}}}");
  await page.addInitScript({ path: path.join(web, 'bridge.js') });
  await page.addInitScript({ path: path.join(web, 'page.js') });
  const url = 'http://127.0.0.1:8791/';
  const call = (f, a) => page.evaluate(([f, a]) => VD[f](a), [f, a]);
  const click = async (x, y, o = {}) => { await call('pointer', { t: 'move', x, y, m: 0 }); const d = await call('pointer', { t: 'down', x, y, b: 0, n: 1, m: 0, ...o }); const u = await call('pointer', { t: 'up', x, y, b: 0, n: 1, m: 0, ...o }); return { ...d, ...u }; };
  const type = async (s) => { for (const c of s) await call('key', { k: c, c: '', x: c, m: 0 }); };
  const press = (k, m = 0) => call('key', { k, c: k, m });
  const val = (id) => page.evaluate((i) => document.getElementById(i).value, id);
  const only = process.argv[2]; let failed = 0, n = 0;
  const t = async (name, fn) => {
    if (only && !name.includes(only)) return;
    n++; await page.goto(url); await page.waitForTimeout(150); posts.length = 0;
    try { await fn(); console.log('PASS', name); } catch (e) { failed++; console.log('FAIL', name, '\n   ', e.message.split('\n').slice(0, 8).join('\n    ')); }
  };
  await t('Link klicken', async () => { await click(20, 58); assert(page.url().endsWith('#ziel')); });
  await t('Ereignisfolge', async () => { await click(20, 58); assert.deepEqual((await page.evaluate(() => log)).filter((x) => !x.startsWith('focus')), ['pointerdown:link', 'mousedown:link', 'pointerup:link', 'mouseup:link', 'click:link']); });
  await t('Feld: tippen, Pfeile, loeschen, absenden', async () => {
    const s = await click(50, 92); assert(s.editable && s.caret, JSON.stringify(s));
    await type('Grüße @'); assert.equal(await val('name'), 'Grüße @');
    await press('ArrowLeft'); await press('Backspace'); await type('_'); assert.equal(await val('name'), 'Grüße_@');
    await press('ArrowLeft', 4 | 1); await type('X'); assert.equal(await val('name'), 'X@');
    await press('Enter'); assert((await page.evaluate(() => log)).includes('submit:X@'));
  });
  await t('Feld: Klick setzt die Marke an die richtige Stelle', async () => {
    await click(50, 92); await type('iiiiiWWWWW'); const c = await call('state');
    await press('Home'); const h = await call('state'); await press('ArrowRight'); const one = await call('state');
    assert(h.caret[0] < one.caret[0] && one.caret[0] < c.caret[0]);
    await click(one.caret[0] + 0.5, 92); assert.equal(await page.evaluate(() => name_.selectionStart), 1);
  });
  await t('Mehrzeilig: Zeilen, hoch und runter, Scrollen zur Marke', async () => {
    await click(50, 150); await type('abc'); await press('Enter'); await type('defgh'); await press('ArrowUp'); await type('1');
    assert.equal(await val('ta'), 'abc1\ndefgh');
    await press('ArrowDown'); await type('2'); assert.match(await val('ta'), /abc1\nde?f?g?h?2|abc1\ndefg?2/);
    await press('a', 8); await type('neu'); assert.equal(await val('ta'), 'neu');
    for (let i = 0; i < 8; i++) await press('Enter');
    await type('x'); const s = await call('state'); assert(s.caret && s.caret[1] < 210, JSON.stringify(s));
  });
  await t('Mehrzeilig: Markieren durch Ziehen', async () => {
    await click(50, 150); await type('Hallo Welt');
    await call('pointer', { t: 'down', x: 13, y: 132, b: 0, n: 1, m: 0 }); await call('pointer', { t: 'move', x: 50, y: 132, m: 0 }); const s = await call('pointer', { t: 'up', x: 50, y: 132, b: 0, n: 1, m: 0 });
    assert(s.rects.length === 1); const c = await call('copy'); assert.match(c.text, /^Hall?o?$/);
    await click(20, 132, { n: 2 }); assert.equal((await call('copy')).text, 'Hallo');
    assert.equal((await call('copy', true)).text, 'Hallo'); assert.equal(await val('ta'), ' Welt');
    await call('paste', 'Zeile1\nZeile2'); assert.equal(await val('ta'), 'Zeile1\nZeile2 Welt');
  });
  await t('Seitentext markieren und kopieren', async () => {
    await call('pointer', { t: 'down', x: 11, y: 25, b: 0, n: 1, m: 0 }); await call('pointer', { t: 'move', x: 80, y: 25, m: 0 }); const s = await call('pointer', { t: 'up', x: 80, y: 25, b: 0, n: 1, m: 0 });
    assert(s.rects.length); assert.match((await call('copy')).text, /^Alpha/);
    await click(70, 25, { n: 2 }); assert.equal((await call('copy')).text.trim(), 'Beta');
  });
  await t('contenteditable', async () => { const s = await click(180, 230); assert(s.editable && s.caret); await press('End'); await type(' mehr'); await press('Enter'); await type('Z2'); assert.equal(await page.evaluate(() => ce.innerText.replace(/\u00a0/g, ' ')), 'Text mehr\nZ2'); });
  await t('Auswahlliste', async () => { const s = await click(30, 290); assert.equal(s.select.items.length, 3); assert(s.select.items[2].off); await call('choose', 1); assert.equal(await val('se'), 'Zwei'); assert((await page.evaluate(() => log)).includes('change:se')); });
  await t('Haken und Beschriftung', async () => { await click(126, 288); assert(await page.evaluate(() => cb.checked)); await click(165, 290); assert(!(await page.evaluate(() => cb.checked))); await press(' '); });
  await t('Schieberegler', async () => { await call('pointer', { t: 'down', x: 20, y: 328, b: 0, n: 1, m: 0 }); await call('pointer', { t: 'move', x: 110, y: 328, m: 0 }); await call('pointer', { t: 'up', x: 110, y: 328, b: 0, n: 1, m: 0 }); assert.equal(await val('rg'), '50'); });
  await t('Datei hochladen', async () => { const s = await click(30, 370); assert(s.file.multiple); assert.equal((await call('files', [{ name: 'a.txt', type: 'text/plain', data: Buffer.from('hä').toString('base64') }])).count, 1); assert.equal(await page.evaluate(() => fi.files[0].text()), 'hä'); });
  await t('Datumsfeld verweist aufs iPhone', async () => { assert.equal((await click(30, 410)).phone, 'date'); });
  await t('Hover', async () => { await call('pointer', { t: 'move', x: 310, y: 60, m: 0 }); await page.waitForTimeout(50); assert.equal(await page.evaluate(() => getComputedStyle(sub).display), 'block'); await call('pointer', { t: 'move', x: 408, y: 60, m: 0 }); assert.equal(await page.evaluate(() => getComputedStyle(sub).display), 'none'); assert.equal(await page.evaluate(() => getComputedStyle(hm).color), 'rgb(1, 2, 3)'); });
  await t('Mausrad: Seite darf das Scrollen selbst uebernehmen', async () => {
    for (const stop of [false, true]) {
      await page.evaluate((s) => sc.addEventListener('wheel', (e) => { e.preventDefault(); if (s) e.stopPropagation(); }, { once: true, passive: false }), stop);
      assert((await call('wheel', { x: 350, y: 150, dx: 0, dy: 100, m: 0 })).done); assert.equal(await page.evaluate(() => sc.scrollTop), 0);
    }
  });
  await t('Mausrad: schon bewegt zaehlt nicht doppelt', async () => {
    await page.evaluate(() => sc.addEventListener('wheel', () => { sc.scrollTop += 100; }, { once: true }));
    await call('wheel', { x: 350, y: 150, dx: 0, dy: 100, m: 0 }); assert.equal(await page.evaluate(() => sc.scrollTop), 100);
  });
  await t('Scrollen innen, dann Seite', async () => { await call('wheel', { x: 350, y: 150, dx: 0, dy: 100, m: 0 }); assert.equal(await page.evaluate(() => sc.scrollTop), 100); await call('wheel', { x: 700, y: 300, dx: 0, dy: 200, m: 0 }); assert.equal(await page.evaluate(() => scrollY), 200); });
  await t('Fremder Rahmen', async () => {
    const s = await call('pointer', { t: 'down', x: 340, y: 260, b: 0, n: 1, m: 0 }); assert(s.frame, JSON.stringify(s)); assert.deepEqual([s.frame.ox, s.frame.oy], [305, 225]);
    await page.waitForTimeout(80); assert(posts.some((p) => p.frame === s.frame.id), 'Rahmen hat sich nicht gemeldet');
    const f = page.frames()[1], x = 340 - s.frame.ox, y = 260 - s.frame.oy;
    await f.evaluate(([x, y]) => { VD.pointer({ t: 'down', x, y, b: 0, n: 1, m: 0 }); VD.pointer({ t: 'up', x, y, b: 0, n: 1, m: 0 }); }, [x, y]);
    assert.equal(await f.evaluate(() => b.textContent), 'geklickt');
  });
  await t('Shadow DOM', async () => { await click(670, 60); assert.equal(await page.evaluate(() => window.shadowHit), 1); });
  await t('Rechtsklick auf Link', async () => { const s = await call('pointer', { t: 'down', x: 20, y: 58, b: 2, n: 1, m: 0 }); assert(s.menu.link.endsWith('#ziel')); });
  await t('Befehl+Klick oeffnet neuen Tab', async () => { const s = await click(20, 58, { m: 8 }); assert(s.open.endsWith('#ziel')); assert(!page.url().includes('#')); });
  await t('Ziehen und Ablegen', async () => {
    await call('pointer', { t: 'down', x: 530, y: 170, b: 0, n: 1, m: 0 });
    for (const x of [540, 580, 620, 640]) await call('pointer', { t: 'move', x, y: 180, m: 0 });
    await call('pointer', { t: 'up', x: 640, y: 180, b: 0, n: 1, m: 0 });
    assert.equal(await page.evaluate(() => dz.textContent), 'Fracht');
  });
  await t('Datei aus dem Desktop ablegen', async () => {
    const list = [{ name: 'b.txt', type: 'text/plain', data: 'eA==' }];
    assert((await call('dropFiles', { x: 640, y: 190, m: 0, list })).dropped); assert.equal(await page.evaluate(() => dz.textContent), 'Datei b.txt');
    await call('dropFiles', { x: 30, y: 370, m: 0, list }); assert.equal(await page.evaluate(() => fi.files[0].name), 'b.txt');
  });
  await t('Tasten folgen dem Fokus in den Rahmen', async () => {
    await call('pointer', { t: 'down', x: 340, y: 305, b: 0, n: 1, m: 0 }); await page.waitForTimeout(80);
    const f = page.frames()[1]; await f.evaluate(() => i.focus());
    const r = await call('key', { k: 'x', c: 'KeyX', x: 'x', m: 0 }); assert(r.frame && r.frame.id, JSON.stringify(r));
    await f.evaluate(() => VD.key({ k: 'x', c: 'KeyX', x: 'x', m: 0 })); assert.equal(await f.evaluate(() => i.value), 'x');
  });
  await t('keypress wie im echten Browser', async () => {
    await page.evaluate(() => { window.kp = []; addEventListener('keypress', (e) => kp.push(e.charCode)); });
    await click(50, 92); await type('aß'); assert.deepEqual(await page.evaluate(() => kp), [97, 223]); assert.equal(await val('name'), 'aß');
  });
  await t('Tabulator', async () => { await click(50, 92); await press('Tab'); assert.equal(await page.evaluate(() => document.activeElement.id), 'go'); await press('Tab', 1); assert.equal(await page.evaluate(() => document.activeElement.id), 'name'); });
  await t('Vollbild', async () => { await page.evaluate(() => para.requestFullscreen()); assert.equal(await page.evaluate(() => document.fullscreenElement.id + ' ' + para.getBoundingClientRect().width), 'para 900'); await press('Escape'); assert.equal(await page.evaluate(() => document.fullscreenElement), null); });
  await t('Emoji loeschen', async () => { await click(50, 92); await call('text', 'a😀'); await press('Backspace'); assert.equal(await val('name'), 'a'); });
  await browser.close(); servers.forEach((s) => s.close());
  console.log(`${n - failed} von ${n} bestanden`); if (failed) process.exitCode = 1;
})();
