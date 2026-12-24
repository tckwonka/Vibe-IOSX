// VibeDesk, Apache-2.0. Laeuft in der Welt der Seite: Vollbild fuellt das Fenster auf dem Monitor statt das iPhone.
(() => {
  // Safari am Mac hat keinen Touchscreen. Ohne das halten Seiten uns fuer ein iPad und zeigen App-Store-Banner
  try { Object.defineProperty(Navigator.prototype, 'maxTouchPoints', { configurable: true, get: () => 0 }); } catch (_) {}
  // Ohne diese Angabe rechnet iOS mit 980 Punkten Breite und zieht die Seite auf einem grossen Monitor unnoetig gross
  if (window === top) addEventListener('DOMContentLoaded', () => {
    if (!document.head || document.querySelector('meta[name=viewport]')) return;
    const m = document.createElement('meta');
    m.name = 'viewport'; m.content = 'width=device-width, initial-scale=1'; document.head.append(m);
  }, { once: true });
  let full = null, saved = null;
  const notify = (on) => { try { webkit.messageHandlers.vdFull.postMessage(on); } catch (_) {} };
  const changed = (el) => {
    for (const t of ['fullscreenchange', 'webkitfullscreenchange']) (el && el.isConnected ? el : document).dispatchEvent(new Event(t, { bubbles: true, composed: true }));
  };
  const STYLE = 'position:fixed!important;inset:0!important;width:100%!important;height:100%!important;max-width:none!important;max-height:none!important;margin:0!important;z-index:2147483647!important;background:#000!important;object-fit:contain!important;transform:none!important';
  function enter() {
    if (full === this) return Promise.resolve();
    if (full) leave();
    full = this; saved = this.getAttribute('style');
    this.setAttribute('style', (saved ? saved + ';' : '') + STYLE);
    notify(true); changed(this);
    return Promise.resolve();
  }
  function leave() {
    if (!full) return Promise.resolve();
    const el = full; full = null;
    if (saved === null) el.removeAttribute('style'); else el.setAttribute('style', saved);
    notify(false); changed(el);
    return Promise.resolve();
  }
  const def = (o, n, d) => { try { Object.defineProperty(o, n, { configurable: true, ...d }); } catch (_) {} };
  for (const n of ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen']) def(Element.prototype, n, { value: enter, writable: true });
  for (const n of ['webkitEnterFullscreen', 'webkitEnterFullScreen']) def(HTMLVideoElement.prototype, n, { value: enter, writable: true });
  for (const n of ['exitFullscreen', 'webkitExitFullscreen', 'webkitCancelFullScreen']) def(Document.prototype, n, { value: leave, writable: true });
  for (const n of ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement']) def(Document.prototype, n, { get: () => full });
  for (const n of ['fullscreenEnabled', 'webkitFullscreenEnabled']) def(Document.prototype, n, { get: () => true });
  def(Document.prototype, 'webkitIsFullScreen', { get: () => !!full });
  addEventListener('keydown', (e) => { if (e.key === 'Escape' && full) leave(); });
  addEventListener('vd-leave-fullscreen', leave);
})();
