/* Embed-modus (?embed=1): de pagina draait als overlay in een andere pagina.
 * Alleen het aanmaakvenster is zichtbaar; sluiten (annuleren of opslaan) meldt dit aan de ouder.
 * Zie assets/overlay.js.
 */
(function () {
  if (new URLSearchParams(location.search).get('embed') !== '1') return;
  document.documentElement.classList.add('embed');
  const st = document.createElement('style');
  st.textContent = 'html.embed, html.embed body { background: transparent !important; } html.embed .sidebar, html.embed .main { display: none !important; }';
  document.head.appendChild(st);
  document.addEventListener('DOMContentLoaded', () => {
    const heeftWo = new URLSearchParams(location.search).has('wo');
    const ov = document.querySelector(heeftWo ? '#drawerOverlay' : '#modalOverlay, #nieuwModalOverlay');
    if (!ov) return;
    let wasOpen = false;
    new MutationObserver(() => {
      const open = ov.classList.contains('open');
      if (wasOpen && !open) parent.postMessage({ mama: 'overlay-gesloten' }, '*');
      wasOpen = open;
    }).observe(ov, { attributes: true, attributeFilter: ['class'] });
  });
})();
