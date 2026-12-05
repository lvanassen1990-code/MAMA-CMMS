// MAMA — inlogcontrole. Laden direct na supabase-js, vóór het pagina-script.
// Geen sessie → naar login.html. Wel sessie → gebruikersblok in de zijbalk vullen.
(function () {
  const SUPABASE_URL = 'https://upsauvbgnvgapnjlosmg.supabase.co';
  const SUPABASE_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVwc2F1dmJnbnZnYXBuamxvc21nIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY0MTY0MDAsImV4cCI6MjExMTk5MjQwMH0._8FEnSj0aMlUpdFBi1lSeRCjmempeVy6n-4pQTPMiPk';
  const loginUrl = new URL('../login.html', document.currentScript.src);

  // Eén Supabase-client per pagina. Meerdere clients op dezelfde sessie kunnen elkaar
  // blokkeren bij het verversen van het token, waarna queries eeuwig blijven hangen.
  // Pagina-scripts roepen zelf supabase.createClient aan: die krijgen deze zelfde client.
  const origCreate = supabase.createClient;
  const clients = {};
  supabase.createClient = function (url, key, opties) {
    if (opties) return origCreate(url, key, opties);
    return clients[url + key] || (clients[url + key] = origCreate(url, key));
  };
  const auth = supabase.createClient(SUPABASE_URL, SUPABASE_KEY).auth;

  // Niets tonen tot de sessie bekend is (voorkomt een flits van lege data)
  document.documentElement.style.visibility = 'hidden';

  let uitloggen = false;

  function naarLogin() {
    const url = new URL(loginUrl);
    if (!uitloggen) url.searchParams.set('next', location.pathname + location.search);
    location.replace(url);
  }

  window.mamaLogout = async function () {
    uitloggen = true;
    await auth.signOut({ scope: 'local' });   // local: lukt ook zonder netwerk
    naarLogin();
  };

  // Andere tab logt uit → hier ook weg
  auth.onAuthStateChange((event) => { if (event === 'SIGNED_OUT') naarLogin(); });

  // Promise met { naam, rol, tenant_id } van de ingelogde medewerker (of null)
  window.mamaUser = auth.getSession().then(async ({ data }) => {
    if (!data.session) { naarLogin(); return null; }
    const sb = supabase.createClient(SUPABASE_URL, SUPABASE_KEY);
    const { data: m } = await sb.from('monteurs')
      .select('naam, rol, tenant_id').eq('user_id', data.session.user.id).maybeSingle();
    const user = m || { naam: data.session.user.email, rol: '', tenant_id: null };
    vulZijbalk(user);
    document.documentElement.style.visibility = '';
    return user;
  });

  function vulZijbalk(user) {
    const zet = () => {
      const naam = document.querySelector('.user-name');
      if (!naam) return;
      naam.textContent = user.naam;
      document.querySelector('.user-role').textContent = user.rol || '';
      const av = document.querySelector('.user-avatar');
      if (av) av.textContent = user.naam.split(/[\s@.]+/).filter(Boolean).slice(0, 2).map(w => w[0].toUpperCase()).join('');
      // Uitlogknop altijd tonen (niet elke pagina heeft het tandwiel-icoon)
      document.querySelector('.user-row .ti-settings')?.remove();
      const row = document.querySelector('.user-row');
      if (row && !row.querySelector('.mama-logout')) {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'mama-logout';
        btn.title = 'Uitloggen';
        btn.setAttribute('aria-label', 'Uitloggen');
        btn.innerHTML = '<i class="ti ti-logout"></i> Uitloggen';
        btn.style.cssText = 'margin-left:auto;display:flex;align-items:center;gap:4px;padding:4px 8px;cursor:pointer;'
          + 'font:inherit;font-size:11px;color:var(--text-2);background:var(--surface);'
          + 'border:var(--border-width) solid var(--border-strong);border-radius:var(--radius-sm);';
        btn.onclick = window.mamaLogout;
        row.appendChild(btn);
      }
    };
    document.readyState === 'loading' ? document.addEventListener('DOMContentLoaded', zet) : zet();
  }
})();
