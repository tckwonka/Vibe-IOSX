// VibeDesk, Apache-2.0. Laeuft in jeder Webseite in einer eigenen, fuer die Seite unsichtbaren JavaScript-Welt.
//
// Der Monitor am iPhone nimmt laut iOS keine Eingaben an. Zeiger und Tasten kommen deshalb vom iPhone hierher und
// werden als DOM-Ereignisse nachgestellt, samt der Standardreaktion des Browsers (Fokus, Markieren, Tippen, Scrollen).
// Koordinaten sind CSS-Pixel des jeweiligen Rahmens. Jede Funktion antwortet mit einem einfachen Objekt.
(() => {
  if (globalThis.VD) return;
  const SHIFT = 1, CTRL = 2, ALT = 4, META = 8;
  const post = (m) => { try { webkit.messageHandlers.vd.postMessage(m); } catch (_) {} };
  const S = { over: null, down: null, buttons: 0, drag: null, select: null, file: null, goalX: null };
  const TEXT_TYPES = new Set(['text', 'search', 'url', 'tel', 'email', 'password', 'number', '']);
  const OFFSETS = new Set(['text', 'search', 'url', 'tel', 'password', '']);
  // Der Browser zeigt dafuer eigene Auswahlfenster, die ohne echte Beruehrung nicht aufgehen
  const PHONE_TYPES = new Set(['date', 'time', 'datetime-local', 'month', 'week', 'color']);

  const isInput = (e) => e instanceof HTMLInputElement;
  const isControl = (e) => e instanceof HTMLTextAreaElement || (isInput(e) && TEXT_TYPES.has(e.type));
  const hasOffsets = (e) => e instanceof HTMLTextAreaElement || (isInput(e) && OFFSETS.has(e.type));
  const isEditable = (e) => !!e && ((isControl(e) && !e.disabled && !e.readOnly) || e.isContentEditable === true);
  const active = () => {
    let e = document.activeElement;
    while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
    return e;
  };
  const parent = (e) => e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host) || null;
  const closest = (e, test) => { for (; e; e = parent(e)) if (test(e)) return e; return null; };
  const hit = (x, y) => {
    let e = document.elementFromPoint(x, y);
    while (e && e.shadowRoot) {
      const inner = e.shadowRoot.elementFromPoint(x, y);
      if (!inner || inner === e) break;
      e = inner;
    }
    return e || document.documentElement;
  };
  const mods = (m) => ({ shiftKey: !!(m & SHIFT), ctrlKey: !!(m & CTRL), altKey: !!(m & ALT), metaKey: !!(m & META) });
  const linkOf = (e) => closest(e, (n) => (n instanceof HTMLAnchorElement || n instanceof HTMLAreaElement) && n.href);

  // MARK: Zeiger

  function mouse(type, target, p, extra = {}) {
    const pointer = type.startsWith('pointer');
    const init = {
      bubbles: !/enter$|leave$/.test(type), cancelable: !/enter$|leave$/.test(type), composed: true, view: window,
      clientX: p.x, clientY: p.y, screenX: p.x + window.screenX, screenY: p.y + window.screenY,
      movementX: p.mx || 0, movementY: p.my || 0, button: p.b || 0, buttons: S.buttons, detail: p.n || 0, ...mods(p.m), ...extra,
    };
    const ev = pointer
      ? new PointerEvent(type, { ...init, detail: 0, pointerId: 1, pointerType: 'mouse', isPrimary: true, pressure: S.buttons ? 0.5 : 0 })
      : new MouseEvent(type, init);
    return target.dispatchEvent(ev);
  }

  function setOver(target, p) {
    const old = S.over;
    if (old === target) return;
    const chain = (e) => { const c = []; for (; e; e = parent(e)) c.push(e); return c; };
    const from = old && old.isConnected ? chain(old) : [], to = target ? chain(target) : [];
    const inTo = new Set(to), inFrom = new Set(from);
    for (const kind of ['pointer', 'mouse']) {
      if (from.length) {
        mouse(kind + 'out', old, p, { relatedTarget: target });
        for (const e of from) if (!inTo.has(e)) mouse(kind + 'leave', e, p, { relatedTarget: target });
      }
      if (target) {
        mouse(kind + 'over', target, p, { relatedTarget: old });
        for (const e of to.slice().reverse()) if (!inFrom.has(e)) mouse(kind + 'enter', e, p, { relatedTarget: old });
      }
    }
    Hover.set(from.filter((e) => !inTo.has(e)), to.filter((e) => !inFrom.has(e)));
    S.over = target;
  }

  function cursorAt(e, x, y) {
    const c = getComputedStyle(e).cursor;
    if (c && c !== 'auto') return c.split(',').pop().trim();
    if (linkOf(e)) return 'pointer';
    if (isControl(e) || e.isContentEditable) return 'text';
    if (getComputedStyle(e).userSelect === 'none' || getComputedStyle(e).webkitUserSelect === 'none') return 'default';
    const r = caretAt(x, y);
    if (r && r.startContainer.nodeType === 3 && e.contains(r.startContainer)) {
      const probe = document.createRange();
      probe.selectNodeContents(r.startContainer);
      for (const b of probe.getClientRects()) if (x >= b.left && x <= b.right && y >= b.top && y <= b.bottom) return 'text';
    }
    return 'default';
  }

  function caretAt(x, y) {
    if (document.caretRangeFromPoint) return document.caretRangeFromPoint(x, y);
    const p = document.caretPositionFromPoint && document.caretPositionFromPoint(x, y);
    if (!p) return null;
    const r = document.createRange();
    r.setStart(p.offsetNode, p.offset);
    return r;
  }

  const FOCUSABLE = 'a[href],area[href],button,input,select,textarea,iframe,[tabindex],[contenteditable=""],[contenteditable="true"],summary,audio[controls],video[controls]';
  const focusable = (e) => e.matches && (e.matches(FOCUSABLE) || e.isContentEditable) && !e.disabled;

  /// Setzt den Fokus. Ohne aktives Fenster melden manche Engines das nicht an die Seite, dann holen wir es nach.
  function focus(e) {
    const old = active();
    if (e === old) return;
    let seen = false;
    const note = () => { seen = true; };
    const target = e || old;
    if (!target) return;
    const type = e ? 'focus' : 'blur';
    target.addEventListener(type, note, { once: true, capture: true });
    if (e) e.focus({ preventScroll: true }); else if (old && old !== document.body) old.blur(); else return;
    target.removeEventListener(type, note, { capture: true });
    if (seen) return;
    if (old && old !== document.body && old !== e) {
      old.dispatchEvent(new FocusEvent('blur', { relatedTarget: e, composed: true }));
      old.dispatchEvent(new FocusEvent('focusout', { relatedTarget: e, bubbles: true, composed: true }));
    }
    if (e && active() === e) {
      e.dispatchEvent(new FocusEvent('focus', { relatedTarget: old, composed: true }));
      e.dispatchEvent(new FocusEvent('focusin', { relatedTarget: old, bubbles: true, composed: true }));
    }
  }

  function defaultDown(target, p) {
    const f = closest(target, focusable);
    const label = closest(target, (n) => n instanceof HTMLLabelElement);
    if (!(label && label.control)) focus(f);
    if (p.b !== 0) return;
    const sel = getSelection();
    if (isInput(target) && target.type === 'range' && !target.disabled) {
      S.drag = { kind: 'range', el: target, before: target.value };
      dragRange(p.x);
      return;
    }
    if (isControl(target)) {
      if (!hasOffsets(target)) { target.select && p.n > 1 && target.select(); return; }
      const at = Mirror.offset(target, p.x, p.y);
      if (p.n >= 3) target.select();
      else if (p.n === 2) target.setSelectionRange(...wordAt(target.value, at));
      else {
        const anchor = (p.m & SHIFT) ? (target.selectionDirection === 'backward' ? target.selectionEnd : target.selectionStart) : at;
        setSel(target, anchor, at);
        S.drag = { kind: 'control', el: target, anchor };
      }
      return;
    }
    if (getComputedStyle(target).webkitUserSelect === 'none' || getComputedStyle(target).userSelect === 'none') return;
    if (closest(target, (n) => n instanceof HTMLButtonElement || n instanceof HTMLSelectElement)) return;
    const r = caretAt(p.x, p.y);
    if (!r) return;
    if ((p.m & SHIFT) && sel.anchorNode) sel.extend(r.startContainer, r.startOffset);
    else sel.collapse(r.startContainer, r.startOffset);
    if (p.n === 2) { sel.modify('move', 'backward', 'word'); sel.modify('extend', 'forward', 'word'); }
    else if (p.n >= 3) { sel.modify('move', 'backward', 'paragraphboundary'); sel.modify('extend', 'forward', 'paragraphboundary'); }
    // Links zieht man nicht zum Markieren, ein Klick mit leichtem Zittern soll ein Klick bleiben
    else if (!linkOf(target) && !(S.down && S.down.draggable)) S.drag = { kind: 'text' };
  }

  function dragRange(x) {
    const el = S.drag.el, r = el.getBoundingClientRect();
    const min = +(el.min || 0), max = +(el.max || 100);
    let f = Math.min(1, Math.max(0, (x - r.left - 8) / Math.max(1, r.width - 16)));
    if (getComputedStyle(el).direction === 'rtl') f = 1 - f;
    const old = el.value;
    el.value = String(min + f * (max - min));
    if (el.value !== old) el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
  }

  function dragTo(p) {
    const d = S.drag;
    if (!d) return;
    if (d.kind === 'range') dragRange(p.x);
    else if (d.kind === 'control') setSel(d.el, d.anchor, Mirror.offset(d.el, p.x, p.y));
    else {
      const r = caretAt(p.x, p.y), sel = getSelection();
      if (r && sel.anchorNode) sel.extend(r.startContainer, r.startOffset);
    }
  }

  // MARK: Ziehen und Ablegen

  const dragEvent = (type, target, p, dt, extra) => target.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: !/end$|leave$/.test(type), composed: true, view: window, clientX: p.x, clientY: p.y, screenX: p.x, screenY: p.y, dataTransfer: dt, ...mods(p.m), ...extra }));

  function dndMove(target, p) {
    const d = S.dnd;
    if (d.source) dragEvent('drag', d.source, p, d.dt);
    if (d.over !== target) {
      const old = d.over;
      d.over = target;
      dragEvent('dragenter', target, p, d.dt, { relatedTarget: old });
      if (old && old.isConnected) dragEvent('dragleave', old, p, d.dt, { relatedTarget: target });
    }
    d.ok = !dragEvent('dragover', target, p, d.dt);
  }
  function dndEnd(target, p) {
    dndMove(target, p);
    const d = S.dnd;
    S.dnd = null;
    if (d.ok) dragEvent('drop', target, p, d.dt); else dragEvent('dragleave', target, p, d.dt);
    if (d.source && d.source.isConnected) dragEvent('dragend', d.source, p, d.dt);
    return d.ok;
  }
  /// Dateien aus dem Desktop auf eine Seite ziehen.
  function dropFiles(p) {
    const target = hit(p.x, p.y), f = frameAt(target, p.x, p.y);
    if (f) return { frame: f };
    const input = closest(target, (e) => isInput(e) && e.type === 'file') || (closest(target, (n) => n instanceof HTMLLabelElement) || {}).control;
    if (isInput(input) && input.type === 'file') { S.file = input; return files(p.list); }
    S.dnd = { source: null, dt: transfer(p.list), over: null, ok: false };
    return { dropped: dndEnd(target, p) };
  }

  function frameAt(e, x, y) {
    if (!(e instanceof HTMLIFrameElement || e instanceof HTMLFrameElement)) return null;
    let id = Frames.get(e);
    const r = e.getBoundingClientRect(), k = e.offsetWidth ? r.width / e.offsetWidth : 1;
    return { id, ox: r.left + e.clientLeft * k, oy: r.top + e.clientTop * k, k };
  }

  const Frames = {
    ids: new WeakMap(),
    get(e) {
      let id = this.ids.get(e);
      if (!id) {
        id = Array.from(crypto.getRandomValues(new Uint32Array(4)), (n) => n.toString(16)).join('');
        this.ids.set(e, id);
        e.addEventListener('load', () => { this.ids.delete(e); }, { once: true });
        // Der Rahmen meldet sich mit dieser Zufallszahl selbst bei der App. So findet sie ihn auch bei fremden Seiten.
        try { e.contentWindow.postMessage({ __vd: id }, '*'); } catch (_) {}
      }
      return id;
    },
  };
  addEventListener('message', (e) => {
    if (e.data && typeof e.data.__vd === 'string' && e.source === window.parent && window.parent !== window) {
      e.stopImmediatePropagation();
      post({ frame: e.data.__vd });
    }
  }, true);

  function pointer(p) {
    const target = hit(p.x, p.y);
    const out = {};
    const captured = S.buttons && S.down ? S.down.target : null;
    if (!captured || p.t === 'down') {
      const f = frameAt(target, p.x, p.y);
      if (f) {
        setOver(target, p);
        if (p.t === 'down') focus(target);
        return { frame: f };
      }
    }
    if (p.t === 'leave') { setOver(null, p); return out; }
    if (p.t === 'move') {
      const d = S.down;
      if (d && d.draggable && Math.hypot(p.x - d.x, p.y - d.y) > 4) {
        const source = d.draggable, dt = new DataTransfer();
        d.draggable = null;
        if (dragEvent('dragstart', source, p, dt)) { mouse('pointercancel', source, p); S.drag = null; S.dnd = { source, dt, over: null, ok: false }; }
      }
      if (S.dnd) { dndMove(target, p); return { cursor: S.dnd.ok ? 'grabbing' : 'not-allowed' }; }
      setOver(target, p);
      const to = captured && S.down.capture && captured.isConnected ? captured : target;
      mouse('pointermove', to, p); mouse('mousemove', to, p);
      if (S.buttons & 1) dragTo(p);
      out.cursor = cursorAt(target, p.x, p.y);
      if (S.drag) Object.assign(out, state());
      return out;
    }
    const bit = p.b === 0 ? 1 : p.b === 2 ? 2 : 4;
    if (p.t === 'down') {
      setOver(target, p);
      S.buttons |= bit; S.drag = null; S.goalX = null;
      S.down = { target, capture: isInput(target) && target.type === 'range' };
      const compat = mouse('pointerdown', target, p);
      const sel = closest(target, (n) => n instanceof HTMLSelectElement);
      const go = compat ? mouse('mousedown', target, p) : true;
      S.down.compat = compat;
      if (go && p.b === 0 && !isEditable(target)) Object.assign(S.down, { x: p.x, y: p.y, draggable: closest(target, (e) => e.getAttribute && e.getAttribute('draggable') === 'true') });
      if (go && target.isConnected) defaultDown(target, p);
      if (go && p.b === 0 && sel && !sel.disabled && !sel.multiple && sel.size <= 1) out.select = openSelect(sel);
      if (p.b === 2) Object.assign(out, contextMenu(target, p));
      return Object.assign(out, state());
    }
    if (p.t === 'up' && S.dnd) {
      dndEnd(target, p);
      S.buttons = 0; S.down = null;
      return state();
    }
    if (p.t === 'up') {
      if (S.drag) dragTo(p);
      S.buttons &= ~bit;
      const down = S.down;
      if (S.drag && S.drag.kind === 'range' && S.drag.before !== S.drag.el.value) S.drag.el.dispatchEvent(new Event('change', { bubbles: true }));
      const selected = S.drag && S.drag.kind === 'text' && !getSelection().isCollapsed;
      S.drag = null;
      mouse('pointerup', target, p);
      if (!down || down.compat) mouse('mouseup', target, p);
      if (down && down.target.isConnected) {
        const common = closest(target, (n) => n === down.target || n.contains(down.target));
        if (common) Object.assign(out, click(common, p, selected));
      }
      if (!S.buttons) S.down = null;
      return Object.assign(out, state());
    }
    return out;
  }

  function click(target, p, selected) {
    const link = linkOf(target);
    if (p.b === 1 || (p.b === 0 && link && (p.m & (META | CTRL)))) {
      // Der Link soll in einem neuen Tab aufgehen, nicht hier
      const stop = (e) => e.preventDefault();
      if (link) window.addEventListener(p.b === 1 ? 'auxclick' : 'click', stop, { once: true, capture: true });
      mouse(p.b === 1 ? 'auxclick' : 'click', target, p);
      window.removeEventListener(p.b === 1 ? 'auxclick' : 'click', stop, { capture: true });
      return link ? { open: link.href } : {};
    }
    if (p.b !== 0) return {};
    const input = closest(target, isInput);
    if (input && !input.disabled && (input.type === 'file' || PHONE_TYPES.has(input.type))) {
      const stop = (e) => e.preventDefault();
      // Nur die Standardreaktion verhindern, die Seite bekommt den Klick trotzdem
      input.addEventListener('click', stop, { once: true });
      mouse('click', target, p);
      input.removeEventListener('click', stop);
      return input.type === 'file' ? openFile(input) : { phone: input.type };
    }
    mouse('click', target, p);
    if (p.n === 2) mouse('dblclick', target, p);
    if (target instanceof HTMLMediaElement && target.controls) media(target, p);
    const label = closest(target, (n) => n instanceof HTMLLabelElement);
    if (label && label.control && !selected) focus(label.control);
    return {};
  }

  /// Die eingebauten Bedienelemente sind fuer uns unsichtbar: unten springen, sonst Start und Pause.
  function media(el, p) {
    const r = el.getBoundingClientRect(), f = (p.x - r.left - 60) / Math.max(1, r.width - 120);
    if (p.y > r.bottom - 44 && f >= 0 && f <= 1 && isFinite(el.duration)) el.currentTime = f * el.duration;
    else if (el.paused) el.play().catch(() => {}); else el.pause();
  }

  function contextMenu(target, p) {
    if (!mouse('contextmenu', target, p)) return {};
    const link = linkOf(target), img = closest(target, (n) => n instanceof HTMLImageElement);
    return { menu: { link: link ? link.href : null, image: img ? (img.currentSrc || img.src) : null, text: selectedText(), editable: isEditable(closest(target, isEditable)) } };
  }

  function wheel(p) {
    const target = hit(p.x, p.y);
    const f = frameAt(target, p.x, p.y);
    if (f && !p.own) return { frame: f };
    const ev = new WheelEvent('wheel', { bubbles: true, cancelable: true, composed: true, view: window, clientX: p.x, clientY: p.y, deltaX: p.dx, deltaY: p.dy, deltaMode: 0, ...mods(p.m) });
    // WebKit scrollt nach einem nachgestellten Radereignis teils selbst. Das unterbinden wir, sonst zaehlt es doppelt.
    let prevented = false, reached = false;
    const last = (e) => { reached = true; prevented = e.defaultPrevented; e.preventDefault(); };
    addEventListener('wheel', last, { passive: false });
    const before = [];
    for (let e = target; e; e = parent(e)) if (e.scrollHeight > e.clientHeight || e.scrollWidth > e.clientWidth) before.push([e, e.scrollTop, e.scrollLeft]);
    const ok = target.dispatchEvent(ev);
    removeEventListener('wheel', last);
    if (reached ? prevented : !ok) return { done: true };
    // Schon bewegt, von der Seite selbst oder von einem WebKit, das sich nicht abhalten laesst (iOS 26.5)
    if (before.some(([e, t, l]) => e.scrollTop !== t || e.scrollLeft !== l)) return { done: true };
    return { done: scrollFrom(target, p.dx, p.dy) };
  }

  /// Scrollt das innerste Element, das sich in diese Richtung noch bewegen laesst. false: ganz am Rand.
  function scrollFrom(start, dx, dy) {
    const root = document.scrollingElement || document.documentElement;
    for (let e = start; e; e = parent(e)) {
      if (e === root || e === document.body || e === document.documentElement) break;
      const s = getComputedStyle(e);
      const y = dy && /auto|scroll|overlay/.test(s.overflowY) && e.scrollHeight > e.clientHeight + 1;
      const x = dx && /auto|scroll|overlay/.test(s.overflowX) && e.scrollWidth > e.clientWidth + 1;
      if (!x && !y && !(e instanceof HTMLTextAreaElement)) continue;
      const [t, l] = [e.scrollTop, e.scrollLeft];
      // Feste Ziele statt scrollBy: Unter iOS 26.5 landete ein relativer Schritt doppelt so weit
      e.scrollTo({ left: l + dx, top: t + dy, behavior: 'instant' });
      if (e.scrollTop !== t || e.scrollLeft !== l) return true;
      if (y && s.overscrollBehaviorY !== 'auto' && s.overscrollBehaviorY) return true;
    }
    const [t, l] = [root.scrollTop, root.scrollLeft];
    window.scrollTo({ left: l + dx, top: t + dy, behavior: 'instant' });
    return root.scrollTop !== t || root.scrollLeft !== l;
  }

  // MARK: Auswahllisten und Dateien

  function openSelect(el) {
    S.select = el;
    const r = el.getBoundingClientRect(), items = [];
    for (const o of el.options) items.push({ label: o.label || o.text, off: o.disabled || (o.parentElement.disabled === true), on: o.selected, group: o.parentElement instanceof HTMLOptGroupElement ? o.parentElement.label : null });
    return { x: r.left, y: r.bottom, w: r.width, items: items.slice(0, 2000) };
  }
  function choose(i) {
    const el = S.select;
    if (!el || !el.isConnected || el.selectedIndex === i) return {};
    el.selectedIndex = i;
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return {};
  }
  function openFile(el) {
    S.file = el;
    return { file: { multiple: el.multiple, accept: el.accept || '' } };
  }
  function transfer(list) {
    const dt = new DataTransfer();
    for (const f of list) {
      const raw = atob(f.data), bytes = new Uint8Array(raw.length);
      for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
      dt.items.add(new File([bytes], f.name, { type: f.type }));
    }
    return dt;
  }
  function files(list) {
    const el = S.file;
    if (!el || !el.isConnected) return {};
    el.files = transfer(list).files;
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return { count: el.files.length };
  }

  // MARK: Text

  const setSel = (el, a, b) => el.setSelectionRange(Math.min(a, b), Math.max(a, b), b < a ? 'backward' : 'forward');
  function wordAt(s, i) {
    const w = /[\p{L}\p{N}_]/u;
    let a = i, b = i;
    while (a > 0 && w.test(s[a - 1])) a--;
    while (b < s.length && w.test(s[b])) b++;
    return a === b ? [i, Math.min(s.length, i + 1)] : [a, b];
  }

  /// Nachbau eines Textfelds als normales Element, um Zeichenpositionen darin zu messen.
  const Mirror = {
    with(el, use) {
      const cs = getComputedStyle(el), r = el.getBoundingClientRect();
      const host = document.createElement('div'), root = host.attachShadow({ mode: 'closed' }), box = document.createElement('div');
      for (const k of ['fontFamily', 'fontSize', 'fontWeight', 'fontStyle', 'fontVariant', 'fontStretch', 'letterSpacing', 'wordSpacing', 'textIndent', 'textTransform', 'textAlign', 'direction', 'tabSize',
        'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'borderTopWidth', 'borderRightWidth', 'borderBottomWidth', 'borderLeftWidth', 'wordBreak', 'overflowWrap']) box.style[k] = cs[k];
      const area = el instanceof HTMLTextAreaElement;
      Object.assign(box.style, { position: 'fixed', left: r.left + 'px', top: r.top + 'px', width: (area ? el.clientWidth + el.clientLeft * 2 : r.width) + 'px', height: r.height + 'px', boxSizing: 'border-box',
        borderStyle: 'solid', borderColor: 'transparent', visibility: 'hidden', overflow: 'hidden', margin: 0, whiteSpace: area ? (el.wrap === 'off' ? 'pre' : 'pre-wrap') : 'pre',
        overflowWrap: area ? 'break-word' : 'normal', lineHeight: area ? cs.lineHeight : (r.height - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom) - parseFloat(cs.borderTopWidth) - parseFloat(cs.borderBottomWidth)) + 'px' });
      const value = isInput(el) && el.type === 'password' ? '\u2022'.repeat(el.value.length) : el.value;
      const node = document.createTextNode(value + '\u200b');
      box.appendChild(node); root.appendChild(box);
      document.documentElement.appendChild(host);
      box.scrollTop = el.scrollTop; box.scrollLeft = el.scrollLeft;
      // Ein Kasten ohne Ueberlauf scrollt nicht, dann gleichen wir den Rest von Hand aus
      const fix = { x: el.scrollLeft - box.scrollLeft, y: el.scrollTop - box.scrollTop };
      try { return use(node, value.length, fix); } finally { host.remove(); }
    },
    rect(node, i, fix) {
      const g = document.createRange();
      g.setStart(node, i); g.setEnd(node, i + 1);
      const all = g.getClientRects(), b = all[all.length - 1] || g.getBoundingClientRect();
      return { left: b.left - fix.x, right: b.right - fix.x, top: b.top - fix.y, bottom: b.bottom - fix.y };
    },
    offset(el, x, y) {
      return this.with(el, (node, n, fix) => {
        let lo = 0, hi = n;
        while (lo < hi) {
          const mid = (lo + hi) >> 1, b = this.rect(node, mid, fix);
          const before = b.bottom <= y || (b.top <= y && node.data[mid] !== '\n' && (b.left + b.right) / 2 < x);
          if (before && mid < n) lo = mid + 1; else hi = mid;
        }
        return lo;
      });
    },
    caret(el, i) {
      return this.with(el, (node, n, fix) => { const b = this.rect(node, Math.min(i, n), fix); return [b.left, b.top, 1, b.bottom - b.top]; });
    },
    range(el, a, b) {
      return this.with(el, (node, n, fix) => {
        const g = document.createRange();
        g.setStart(node, a); g.setEnd(node, Math.min(b, n));
        return Array.from(g.getClientRects(), (q) => [q.left - fix.x, q.top - fix.y, q.width, q.height]);
      });
    },
  };

  const clip = (rects, box) => rects.map(([x, y, w, h]) => {
    const l = Math.max(x, box.left), t = Math.max(y, box.top);
    return [l, t, Math.min(x + w, box.right) - l, Math.min(y + h, box.bottom) - t];
  }).filter((r) => r[2] > 0 && r[3] > 0).slice(0, 400);

  /// Schreibmarke und Markierung. iOS zeichnet beide nur im aktiven Fenster, deshalb malt die App sie selbst.
  function state() {
    const el = active(), out = { editable: isEditable(el), caret: null, rects: [] };
    const view = { left: 0, top: 0, right: innerWidth, bottom: innerHeight };
    if (el && hasOffsets(el)) {
      const box = el.getBoundingClientRect();
      if (el.selectionStart === el.selectionEnd) { if (out.editable) out.caret = clip([Mirror.caret(el, el.selectionStart)], box)[0] || null; }
      else out.rects = clip(Mirror.range(el, el.selectionStart, el.selectionEnd), box);
      return out;
    }
    if (el && isControl(el)) { const b = el.getBoundingClientRect(); out.caret = [b.left + 4, b.top + 4, 1, b.height - 8]; return out; }
    const sel = getSelection();
    if (!sel.rangeCount) return out;
    const r = sel.getRangeAt(0);
    if (!r.collapsed) out.rects = clip(Array.from(r.getClientRects(), (q) => [q.left, q.top, q.width, q.height]), view);
    else if (out.editable) {
      let q = r.getClientRects()[0];
      if (!q) {
        const n = r.startContainer.nodeType === 1 ? (r.startContainer.childNodes[r.startOffset] || r.startContainer) : r.startContainer.parentElement;
        const e = n.nodeType === 1 ? n : n.parentElement, b = e.getBoundingClientRect(), lh = parseFloat(getComputedStyle(e).lineHeight) || parseFloat(getComputedStyle(e).fontSize) * 1.2;
        q = { left: b.left, top: b.top, height: Math.min(lh, b.height || lh) };
      }
      out.caret = clip([[q.left, q.top, 1, q.height]], view)[0] || null;
    }
    return out;
  }

  const selectedText = () => {
    const el = active();
    if (el && hasOffsets(el)) return el.type === 'password' ? '' : el.value.slice(el.selectionStart, el.selectionEnd);
    return String(getSelection());
  };

  const inputEvent = (type, inputType, data) => new InputEvent(type, { bubbles: true, cancelable: type === 'beforeinput', composed: true, inputType, data });

  /// Fuehrt einen Bearbeitungsbefehl aus und prueft, ob er gewirkt hat. Sonst direkt am Feld.
  function edit(cmd, text = null) {
    const ok = apply(cmd, text), el = active();
    if (ok && hasOffsets(el)) reveal(el, el.selectionEnd);
    return ok;
  }
  function apply(cmd, text) {
    const el = active();
    if (!isEditable(el)) return false;
    if (!isControl(el)) return document.execCommand(cmd, false, text);
    const before = el.value, a = hasOffsets(el) ? el.selectionStart : null;
    let fired = false;
    const note = () => { fired = true; };
    el.addEventListener('input', note, { once: true, capture: true });
    document.execCommand(cmd, false, text);
    el.removeEventListener('input', note, { capture: true });
    if (fired || el.value !== before) return true;
    const type = cmd === 'insertText' ? 'insertText' : cmd === 'delete' ? 'deleteContentBackward' : cmd === 'forwardDelete' ? 'deleteContentForward' : 'insertLineBreak';
    if (!el.dispatchEvent(inputEvent('beforeinput', type, text))) return true;
    if (a === null) {
      if (cmd === 'delete') el.value = before.slice(0, -1); else if (text) el.value = before + text;
    } else {
      let [s, e] = [el.selectionStart, el.selectionEnd];
      const step = (i, d) => { const c = before.codePointAt(d < 0 ? Math.max(0, i - 2) : i); return c > 0xffff ? 2 : 1; };
      if (cmd === 'delete' && s === e) s = Math.max(0, s - step(s, -1));
      if (cmd === 'forwardDelete' && s === e) e = Math.min(before.length, e + step(e, 1));
      let ins = cmd === 'insertText' ? text : cmd === 'insertLineBreak' ? '\n' : '';
      if (el.maxLength >= 0) ins = ins.slice(0, Math.max(0, el.maxLength - before.length + e - s));
      el.setRangeText(ins, s, e, 'end');
    }
    if (el.value !== before) el.dispatchEvent(inputEvent('input', type, text));
    return true;
  }

  const CODES = { Enter: 13, Tab: 9, Escape: 27, Backspace: 8, Delete: 46, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Home: 36, End: 35, PageUp: 33, PageDown: 34, ' ': 32 };
  function keyEvent(type, p) {
    const k = type === 'keypress' ? p.x.codePointAt(0) : p.k.length === 1 ? p.k.toUpperCase().charCodeAt(0) : CODES[p.k] || (/^F\d+$/.test(p.k) ? 111 + +p.k.slice(1) : 0);
    const e = new KeyboardEvent(type, { key: p.k, code: p.c || '', bubbles: true, cancelable: true, composed: true, view: window, repeat: !!p.r, ...mods(p.m) });
    // Viele Seiten lesen noch die alten Nummern, der Konstruktor setzt sie nicht
    if (type === 'keypress') Object.defineProperty(e, 'charCode', { get: () => k });
    for (const n of ['keyCode', 'which']) Object.defineProperty(e, n, { get: () => k });
    return (active() || document.body || document.documentElement).dispatchEvent(e);
  }

  /// Eine Taste. `x` ist der Text, den sie erzeugt (leer bei Steuertasten).
  function key(p) {
    const ok = keyEvent('keydown', p);
    if (ok) {
      const text = p.x && !(p.m & (META | CTRL)) ? p.x : null;
      if (text && !keyEvent('keypress', p)) {
        // Die Seite verarbeitet das Zeichen selbst
      } else if (text) {
        if (isEditable(active())) edit('insertText', text);
        else if (text === ' ') space(p);
      } else command(p);
    }
    keyEvent('keyup', p);
    return Object.assign({ prevented: !ok }, state());
  }

  function space(p) {
    const el = active();
    if (el && (el instanceof HTMLButtonElement || (isInput(el) && !isControl(el)) || el instanceof HTMLElement && el.tagName === 'SUMMARY')) el.click();
    else scrollFrom(S.over || document.body, 0, innerHeight * 0.85 * (p.m & SHIFT ? -1 : 1));
  }

  function tab(back) {
    const all = Array.from(document.querySelectorAll(FOCUSABLE)).filter((e) => e.tabIndex >= 0 && !e.disabled && e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden');
    all.sort((a, b) => (a.tabIndex || 1e9) - (b.tabIndex || 1e9));
    if (!all.length) return;
    const i = all.indexOf(document.activeElement);
    const next = all[i < 0 ? (back ? all.length - 1 : 0) : (i + (back ? -1 : 1) + all.length) % all.length];
    focus(next);
    next.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    if (hasOffsets(next)) next.select();
  }

  function enter(p) {
    const el = active();
    if (el instanceof HTMLTextAreaElement) edit('insertText', '\n');
    else if (el && el.isContentEditable) document.execCommand(p.m & SHIFT ? 'insertLineBreak' : 'insertParagraph');
    else if (isInput(el) && (isControl(el) || el.type === 'checkbox' || el.type === 'radio')) {
      el.dispatchEvent(new Event('change', { bubbles: true }));
      const form = el.form;
      if (!form) return;
      const button = Array.from(form.elements).find((e) => (e.type === 'submit' || e.type === 'image') && !(e.form !== form));
      if (button) { if (!button.disabled) button.click(); }
      else if (Array.from(form.elements).filter(isControl).length === 1) form.requestSubmit();
    } else if (el && el !== document.body && el.click) el.click();
  }

  function move(p) {
    const el = active(), ext = !!(p.m & SHIFT), fwd = p.k === 'ArrowRight' || p.k === 'ArrowDown' || p.k === 'End';
    const vertical = p.k === 'ArrowUp' || p.k === 'ArrowDown';
    if (isInput(el) && el.type === 'range') {
      if (fwd !== (p.k === 'ArrowDown')) el.stepUp(); else el.stepDown();
      el.dispatchEvent(new Event('input', { bubbles: true, composed: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
      return;
    }
    if (el instanceof HTMLSelectElement) {
      S.select = el; choose(Math.min(el.length - 1, Math.max(0, el.selectedIndex + (fwd ? 1 : -1))));
      return;
    }
    if (!isEditable(el) && !(isControl(el) && hasOffsets(el))) {
      if (ext && !getSelection().isCollapsed) getSelection().modify('extend', fwd ? 'forward' : 'backward', vertical ? 'line' : p.m & ALT ? 'word' : 'character');
      else if (p.k === 'Home' || p.k === 'End' || (vertical && p.m & META)) window.scrollTo({ top: fwd ? 1e9 : 0, behavior: 'instant' });
      else scrollFrom(S.over || document.body, vertical ? 0 : fwd ? 60 : -60, vertical ? (fwd ? 60 : -60) : 0);
      return;
    }
    if (hasOffsets(el)) { moveInControl(el, p, fwd, vertical, ext); return; }
    const unit = p.k === 'Home' || p.k === 'End' || (p.m & META && !vertical) ? 'lineboundary' : p.m & META ? 'documentboundary' : p.m & ALT ? (vertical ? 'paragraph' : 'word') : vertical ? 'line' : 'character';
    const sel = getSelection();
    if (!ext && !sel.isCollapsed && unit === 'character') { if (fwd) sel.collapseToEnd(); else sel.collapseToStart(); return; }
    sel.modify(ext ? 'extend' : 'move', fwd ? 'forward' : 'backward', unit);
  }

  function moveInControl(el, p, fwd, vertical, ext) {
    const v = el.value, back = el.selectionDirection === 'backward';
    const a = back ? el.selectionEnd : el.selectionStart;
    let f = back ? el.selectionStart : el.selectionEnd;
    const line = p.k === 'Home' || p.k === 'End' || (p.m & META && !vertical);
    if (vertical && el instanceof HTMLTextAreaElement && !(p.m & META)) {
      const [x, y, , h] = Mirror.caret(el, f);
      if (S.goalX === null) S.goalX = x;
      const ny = y + h / 2 + (fwd ? h : -h);
      f = Mirror.offset(el, S.goalX, ny);
      if (!fwd && ny < el.getBoundingClientRect().top - el.scrollTop) f = 0;
    } else {
      S.goalX = null;
      if (vertical) f = fwd ? v.length : 0;
      else if (line) {
        if (fwd) { const i = v.indexOf('\n', f); f = i < 0 ? v.length : i; } else f = v.lastIndexOf('\n', f - 1) + 1;
        if (f === 0 && !fwd && el.selectionStart === 0) f = 0;
      } else if (p.m & ALT) {
        const w = /[\p{L}\p{N}_]/u, d = fwd ? 1 : -1, at = (i) => v[fwd ? i : i - 1];
        while (at(f) !== undefined && !w.test(at(f))) f += d;
        while (at(f) !== undefined && w.test(at(f))) f += d;
      } else if (!ext && a !== f) f = fwd ? Math.max(a, f) : Math.min(a, f);
      else {
        const pair = fwd ? v.codePointAt(f) > 0xffff : f > 1 && v.codePointAt(f - 2) > 0xffff;
        f = Math.min(v.length, Math.max(0, f + (fwd ? 1 : -1) * (pair ? 2 : 1)));
      }
    }
    if (ext) setSel(el, a, f); else el.setSelectionRange(f, f);
    reveal(el, f);
  }

  function reveal(el, i) {
    const [x, y, , h] = Mirror.caret(el, i), r = el.getBoundingClientRect();
    if (el instanceof HTMLTextAreaElement) {
      if (y < r.top) el.scrollTop -= r.top - y + 4; else if (y + h > r.bottom) el.scrollTop += y + h - r.bottom + 4;
    }
    if (x < r.left + 4) el.scrollLeft -= r.left - x + 24; else if (x > r.right - 6) el.scrollLeft += x - r.right + 24;
  }

  function command(p) {
    const el = active(), k = p.k, cmd = p.m & (META | CTRL);
    if (!/^Arrow(Up|Down)$/.test(k)) S.goalX = null;
    if (k === 'Tab') tab(!!(p.m & SHIFT));
    else if (k === 'Enter') enter(p);
    else if (k === 'Backspace' || k === 'Delete') {
      if (!isEditable(el)) return;
      const back = k === 'Backspace';
      if (p.m & (META | ALT)) {
        const empty = hasOffsets(el) ? el.selectionStart === el.selectionEnd : getSelection().isCollapsed;
        if (empty) move({ k: back ? 'ArrowLeft' : 'ArrowRight', m: SHIFT | (p.m & META ? META : ALT) });
      }
      edit(back ? 'delete' : 'forwardDelete');
    } else if (/^(Arrow|Home$|End$)/.test(k)) move(p);
    else if (k === 'PageDown' || k === 'PageUp') scrollFrom(S.over || document.body, 0, innerHeight * (k === 'PageDown' ? 0.85 : -0.85));
    else if (cmd && k.toLowerCase() === 'a') selectAll();
    else if (cmd && k.toLowerCase() === 'z') document.execCommand(p.m & SHIFT ? 'redo' : 'undo');
  }

  function selectAll() {
    const el = active();
    if (el && isControl(el)) el.select();
    else if (el && el.isContentEditable) document.execCommand('selectAll');
    else getSelection().selectAllChildren(document.body);
    return state();
  }

  function clipboard(type, text) {
    const dt = new DataTransfer();
    if (text) dt.setData('text/plain', text);
    let ev = new ClipboardEvent(type, { bubbles: true, cancelable: true, composed: true, clipboardData: dt });
    if (!ev.clipboardData) { ev = new Event(type, { bubbles: true, cancelable: true, composed: true }); Object.defineProperty(ev, 'clipboardData', { value: dt }); }
    const ok = (active() || document.body).dispatchEvent(ev);
    return { ok, dt };
  }
  function copy(cut) {
    const text = selectedText(), { ok, dt } = clipboard(cut ? 'cut' : 'copy');
    if (!ok) return { text: dt.getData('text/plain') || text };
    if (cut && text) edit('delete');
    return { text };
  }
  function paste(text) {
    const { ok } = clipboard('paste', text);
    if (ok) {
      const el = active();
      edit('insertText', isInput(el) ? text.replace(/\r?\n/g, ' ') : text);
    }
    return state();
  }

  // MARK: Mauszeiger ueber Elementen
  // Browser setzen :hover nur bei echten Zeigern. Wir kopieren die lesbaren Regeln auf ein eigenes Attribut.
  const Hover = {
    style: null, seen: new Set(), timer: 0,
    set(off, on) {
      for (const e of off) e.removeAttribute('data-vd-hover');
      for (const e of on) if (e !== document.documentElement && e !== document.body) e.setAttribute('data-vd-hover', '');
      if (!this.timer) { this.timer = setTimeout(() => { this.timer = 0; this.scan(); }, this.style ? 1500 : 0); }
    },
    scan() {
      if (!this.style) { this.style = document.createElement('style'); (document.head || document.documentElement).appendChild(this.style); }
      if (!this.style.isConnected) { (document.head || document.documentElement).appendChild(this.style); this.seen.clear(); }
      const target = this.style.sheet;
      if (!target) return;
      let budget = 20000;
      const walk = (rules, wrap) => {
        for (const r of rules) {
          if (--budget < 0) return;
          if (r.selectorText !== undefined) {
            if (r.selectorText.includes(':hover')) {
              const css = wrap(r.selectorText.replace(/:hover/g, '[data-vd-hover]') + '{' + r.style.cssText + '}');
              try { target.insertRule(css, target.cssRules.length); } catch (_) {}
            }
          } else if (r.conditionText !== undefined && r.cssRules) {
            const head = r instanceof CSSMediaRule ? '@media ' : r instanceof CSSSupportsRule ? '@supports ' : null;
            // Geraete ohne Maus melden "hover: none", am Monitor gibt es aber einen Zeiger
            if (head) walk(r.cssRules, (c) => wrap(head + r.conditionText.replace(/\((any-)?hover:\s*hover\)/g, '(min-width: 0px)').replace(/\((any-)?pointer:\s*fine\)/g, '(min-width: 0px)') + '{' + c + '}'));
          }
        }
      };
      for (const s of [...document.styleSheets, ...(document.adoptedStyleSheets || [])]) {
        if (s === target || this.seen.has(s)) continue;
        this.seen.add(s);
        try { walk(s.cssRules, (c) => c); } catch (_) { /* Stylesheet einer fremden Seite, nicht lesbar */ }
      }
    },
  };

  /// Hat ein eingebetteter Rahmen den Fokus, ist er zustaendig. Google Docs etwa tippt in einen unsichtbaren Rahmen.
  const routed = (f) => (a) => {
    const el = active(), frame = el && frameAt(el, 0, 0);
    return frame ? { frame } : f(a);
  };
  const text = (t) => { edit('insertText', t); return state(); };
  globalThis.VD = { pointer, wheel, key: routed(key), state: routed(state), copy: routed(copy), paste: routed(paste), selectAll: routed(selectAll), text: routed(text), choose: routed(choose), files: routed(files), dropFiles, size: () => [innerWidth, innerHeight] };
})();
