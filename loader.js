/* Fitness Cockpit — loader: inloggen, data + persoonlijke teksten ophalen,
   de app in elkaar zetten en starten. Werkt offline met de laatst geladen versie. */
(function () {
  'use strict';
  const cfg = window.__FC_CFG;
  const $ = id => document.getElementById(id);
  const wait = t => { $('wait').style.display = ''; $('login').style.display = 'none'; $('wmsg').textContent = t; $('wmsg').className = 'msg'; };
  const fail = t => { $('wait').style.display = ''; $('login').style.display = 'none'; $('wmsg').textContent = t; $('wmsg').className = 'msg err'; document.querySelector('.spin').style.display = 'none'; };

  if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost')) {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  }

  if (!window.supabase) { fail('Kon de app niet laden. Check je internet en probeer opnieuw.'); return; }
  const sb = window.supabase.createClient(cfg.url, cfg.key, {
    auth: { persistSession: true, autoRefreshToken: true, storageKey: 'fc-auth' }
  });

  const getCache = k => { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } };
  const setCache = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) {} };

  async function pagedRows(table, cols, source) {
    const rows = [];
    for (let from = 0; ; from += 1000) {
      const { data, error } = await sb.from(table).select(cols).eq('source', source).order('id').range(from, from + 999);
      if (error) throw error;
      rows.push(...data);
      if (data.length < 1000) return rows;
    }
  }

  async function launch() {
    wait('Je data ophalen…');
    const tplP = fetch('app/app.template.html', { cache: 'no-cache' }).then(r => { if (!r.ok) throw new Error('template ' + r.status); return r.text(); });
    let pack = null, def = null, offline = false;
    try {
      const [p, w, r] = await Promise.all([
        sb.from('kv_current').select('value').eq('key', 'personal_pack').maybeSingle(),
        pagedRows('workouts_current', 'title,started_at,ended_at,notes,exercises', 'hevy-import'),
        pagedRows('weights_current', 'measured_at,weight_kg', 'renpho-import')
      ]);
      if (p.error) throw p.error;
      pack = p.data ? p.data.value : null;
      def = { w: FC.rowsToHevyCSV(w), r: FC.rowsToRenphoCSV(r) };
      if (pack) setCache('fc-pack', pack);
      setCache('fc-def', def);
    } catch (e) {
      offline = true;
      pack = getCache('fc-pack'); def = getCache('fc-def');
    }
    if (!def) { fail('De eerste keer opstarten heeft internet nodig.'); return; }
    if (!pack) { fail(offline ? 'De eerste keer opstarten heeft internet nodig.'
                              : 'Je persoonlijke profiel ontbreekt nog in Supabase (personal_pack). Zie de installatiestappen.'); return; }
    let tpl;
    try { tpl = await tplP; } catch (e) { fail('Kon de app niet laden. Check je internet en probeer opnieuw.'); return; }

    const want = FC.templateHash(tpl);
    if (want && want !== await FC.packHash(pack)) {
      fail('Je persoonlijke profiel hoort bij een andere app-versie. Plak de nieuwste personal_pack-SQL in Supabase en open de app opnieuw.');
      return;
    }
    const js = v => JSON.stringify(v).replace(/</g, '\\u003c');
    const boot =
      `<script>window.__FC_CFG=${js(cfg)};window.__FC_DEF=${js(def)};window.__FC_OFFLINE=${offline};<\/script>` +
      `<script src="${cfg.supabaseJs}"><\/script><script src="fc-core.js"><\/script><script src="shim.js"><\/script>`;
    const head = document.head.querySelectorAll('link[rel=manifest],meta[name^=apple],meta[name=theme-color],meta[name=mobile-web-app-capable],link[rel=apple-touch-icon],link[rel=icon]');
    const { html, missing } = FC.assemble(tpl, pack, boot, [...head].map(n => n.outerHTML).join(''));
    if (missing) { fail(`Je persoonlijke profiel past niet bij deze app-versie (${missing} teksten ontbreken). Werk personal_pack bij.`); return; }

    // De nieuwe pagina krijgt een eigen Supabase-verbinding; deze stoppen we.
    try { await sb.auth.stopAutoRefresh(); } catch (e) {}
    document.open(); document.write(html); document.close();
  }

  function showLogin(msg) {
    $('wait').style.display = 'none'; $('login').style.display = 'block';
    $('lmsg').textContent = msg || ''; $('lmsg').className = 'msg' + (msg ? ' err' : '');
    $('em').focus();
  }

  $('login').addEventListener('submit', async e => {
    e.preventDefault();
    $('go').disabled = true; $('lmsg').className = 'msg'; $('lmsg').textContent = 'Inloggen…';
    const { error } = await sb.auth.signInWithPassword({ email: $('em').value.trim(), password: $('pw').value });
    $('go').disabled = false;
    if (error) {
      const m = /invalid/i.test(error.message) ? 'E-mail of wachtwoord klopt niet.'
              : /fetch|network/i.test(error.message) ? 'Geen verbinding. Inloggen kan alleen met internet.'
              : 'Inloggen mislukt: ' + error.message;
      showLogin(m); return;
    }
    $('pw').value = '';
    launch();
  });

  sb.auth.getSession().then(({ data }) => { data.session ? launch() : showLogin(); },
                            () => showLogin('Kon niet controleren of je bent ingelogd.'));
})();
