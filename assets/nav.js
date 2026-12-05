// MAMA — gedeelde zijbalk. Eén plek om menu-items toe te voegen.
// Gebruik op elke pagina: <aside class="sidebar"></aside> + <script src="…/assets/nav.js"></script> direct erna.
(function () {
  const root = new URL('../', document.currentScript.src).href;   // projectroot
  const p = (pad) => root + pad;

  const MENU = [
    { sectie: 'Navigatie' },
    { href: 'index.html',            icon: 'layout-dashboard',   label: 'Dashboard' },
    { href: 'pages/assets.html',     icon: 'building-factory-2', label: 'Assets' },
    { href: 'pages/planning.html',   icon: 'calendar-event',     label: 'Planning' },
    { groep: 'navOnderhoud', icon: 'tool', label: 'Onderhoud', items: [
      { href: 'pages/werkorders.html',          icon: 'clipboard-list',    label: 'Werkorders',          badge: 'woBadge' },
      { href: 'pages/storingen.html',           icon: 'alert-triangle',    label: 'Storingen',           badge: 'storingenBadge' },
      { href: 'pages/veiligheidsmeldingen.html', icon: 'shield-exclamation', label: 'Veiligheidsmeldingen', badge: 'vvBadge' },
      { href: 'pages/onderhoudsplannen.html',   icon: 'clipboard-text',    label: 'Onderhoudsplannen' },
      { href: 'pages/werkinstructies.html',     icon: 'list-check',        label: 'Werkinstructies' },
      { href: 'pages/meters.html',              icon: 'gauge',             label: 'Meters' },
    ]},
    { href: 'pages/onderdelen.html', icon: 'box',          label: 'Onderdelen' },
    { href: '#',                     icon: 'shield-check', label: 'Quality Control' },
    { href: '#',                     icon: 'chart-bar',    label: 'Rapportages' },
    { sectie: 'Configuratie', gap: true },
    { groep: 'navGegevens', icon: 'database', label: 'Gegevens', items: [
      { href: 'pages/bedrijf.html',               icon: 'building',           label: 'Bedrijfsgegevens' },
      { href: 'pages/categorieen.html',           icon: 'tag',                label: 'Categorieën' },
      { href: 'pages/locaties.html',              icon: 'map-pin',            label: 'Locaties' },
      { href: 'pages/medewerkers.html',           icon: 'sitemap',            label: 'Organisatie' },
      { href: 'pages/leveranciers.html',          icon: 'truck',              label: 'Leveranciers' },
      { href: 'pages/magazijnlocaties.html',      icon: 'building-warehouse', label: 'Magazijnlocaties' },
      { href: 'pages/onderdeel-categorieen.html', icon: 'category',           label: 'Onderdeel-categorieën' },
    ]},
    { href: 'pages/instellingen.html', icon: 'settings', label: 'Instellingen' },
    { sectie: 'Integraties', gap: true },
    { href: '#', icon: 'brand-windows', label: 'Power BI' },
    { href: '#', icon: 'plug',          label: 'API & Webhooks' },
  ];

  const huidig = location.pathname.split('/').pop() || 'index.html';
  const isActief = (href) => href !== '#' && href.split('/').pop() === huidig;
  const link = (i, sub) =>
    `<a href="${i.href === '#' ? '#' : p(i.href)}" class="nav-item${sub ? ' nav-sub' : ''}${isActief(i.href) ? ' active' : ''}">` +
    `<i class="ti ti-${i.icon}"></i> ${i.label}` +
    (i.badge ? ` <span class="nav-badge" id="${i.badge}"></span>` : '') + '</a>';

  const html = [`
    <div class="sidebar-logo">
      <a class="logo-mark" href="${p('landing/index.html')}" title="Naar de MAMA-website">
        <img src="${p('assets/logo-mark.svg')}" alt="MAMA" style="width:32px;height:32px;border-radius:8px;display:block;flex-shrink:0;" />
        <div><div class="logo-name">MAMA</div><div class="logo-sub">Maintenance Manager</div></div>
      </a>
    </div>`];

  for (const m of MENU) {
    if (m.sectie) html.push(`<div class="sidebar-section"${m.gap ? ' style="margin-top:6px;"' : ''}>${m.sectie}</div>`);
    else if (m.groep) {
      const open = m.items.some(i => isActief(i.href)) || localStorage.getItem(m.groep) !== '1';
      html.push(`<div class="nav-group${open ? '' : ' collapsed'}" id="${m.groep}">
        <div class="nav-group-header" data-nav-toggle="${m.groep}">
          <span class="nav-group-header-left"><i class="ti ti-${m.icon}"></i> ${m.label}</span>
          <i class="ti ti-chevron-down nav-group-chevron"></i>
        </div>
        <div class="nav-group-body">${m.items.map(i => link(i, true)).join('')}</div>
      </div>`);
    } else html.push(link(m, false));
  }

  html.push(`<div class="sidebar-bottom"><div class="user-row">
    <div class="user-avatar"></div><div><div class="user-name"></div><div class="user-role"></div></div>
  </div></div>`);

  const aside = document.querySelector('aside.sidebar');
  aside.innerHTML = html.join('');

  aside.addEventListener('click', (e) => {
    const kop = e.target.closest('[data-nav-toggle]');
    if (!kop) return;
    const g = document.getElementById(kop.dataset.navToggle);
    g.classList.toggle('collapsed');
    localStorage.setItem(g.id, g.classList.contains('collapsed') ? '1' : '0');
  });
})();
