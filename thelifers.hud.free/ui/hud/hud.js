// TheLifers HUD Free page. It only draws: every number comes from main.lua.
(() => {
  const $ = (id) => document.getElementById(id);
  const hud = $('hud'), rings = $('rings'), wallet = $('wallet'), speedo = $('speedo');

  const ICONS = {
    health:  '<path d="M12 20.5s-8-4.8-8-10.6A4.6 4.6 0 0 1 12 7a4.6 4.6 0 0 1 8 2.9c0 5.8-8 10.6-8 10.6z"/>',
    armour:  '<path d="M12 3l7 2.6v5.6c0 4.4-3 7.7-7 9.4-4-1.7-7-5-7-9.4V5.6z"/>',
    stamina: '<path d="M13 3L5 13.5h6L10 21l8-10.5h-6z"/>',
    food:    '<path d="M8 3v7a2 2 0 0 0 2 2v9M6 3v6M10 3v6M17 21V3c-2.2 1.4-3.5 4-3.5 7.5H17"/>',
    water:   '<path d="M12 3.5s6 6.2 6 10.3a6 6 0 0 1-12 0c0-4.1 6-10.3 6-10.3z"/>',
    breath:  '<circle cx="9" cy="14" r="3.6"/><circle cx="16" cy="8.5" r="2.4"/><circle cx="17" cy="16.5" r="1.6"/>',
  };
  const ORDER = [['health', 'Health', true], ['armour', 'Armour', true], ['food', 'Food', false],
                 ['water', 'Water', false], ['stamina', 'Stamina', false], ['breath', 'Breath', false]];
  const R = 28, C = 2 * Math.PI * R;
  const NS = 'http://www.w3.org/2000/svg';

  for (const [key, label, big] of ORDER) {
    const el = document.createElement('div');
    el.className = 'ring' + (big ? ' big' : '');
    el.id = 'r-' + key;
    el.innerHTML =
      '<div class="disc"><svg class="arc" viewBox="0 0 64 64"><circle class="t" cx="32" cy="32" r="' + R + '"/>' +
      '<circle class="f" cx="32" cy="32" r="' + R + '" stroke-dasharray="' + C + '" stroke-dashoffset="' + C + '"/></svg>' +
      '<div class="ico"><svg viewBox="0 0 24 24">' + ICONS[key] + '</svg></div></div>' +
      '<div class="num">0</div><div class="lab">' + label + '</div>';
    rings.appendChild(el);
  }

  // speedometer: a 240 degree arc, open at the bottom
  const A0 = 150, SWEEP = 240, CX = 100, CY = 100, DR = 82;
  const pt = (deg, r) => [CX + r * Math.cos(deg * Math.PI / 180), CY + r * Math.sin(deg * Math.PI / 180)];
  function arc(share) {
    const end = A0 + SWEEP * share;
    const [x0, y0] = pt(A0, DR), [x1, y1] = pt(end, DR);
    return 'M' + x0 + ' ' + y0 + ' A' + DR + ' ' + DR + ' 0 ' + (SWEEP * share > 180 ? 1 : 0) + ' 1 ' + x1 + ' ' + y1;
  }
  $('dtrack').setAttribute('d', arc(1));
  $('dfill').setAttribute('d', arc(0.0001));
  for (let i = 0; i <= 12; i++) {
    const a = A0 + SWEEP * i / 12, p = pt(a, 70), q = pt(a, i % 3 ? 66 : 62);
    const l = document.createElementNS(NS, 'line');
    l.setAttribute('x1', p[0]); l.setAttribute('y1', p[1]); l.setAttribute('x2', q[0]); l.setAttribute('y2', q[1]);
    $('ticks').appendChild(l);
  }

  let config = null, state = null, shown = 0, target = 0, frame = 0;

  function resize() {
    if (!config) return;
    // designed for 1920x1080; follows the size the game gives the page
    const fit = Math.max(0.6, Math.min(window.innerWidth / 1920, window.innerHeight / 1080));
    hud.style.setProperty('--s', fit * config.scale);
  }

  function applyConfig(c) {
    config = c;
    const col = c.colors;
    for (const [key] of ORDER) {
      const el = $('r-' + key);
      el.style.setProperty('--fill', col[key].fill);
      el.style.setProperty('--track', col[key].track);
    }
    speedo.style.setProperty('--sfill', col.speedometer.fill);
    speedo.style.setProperty('--track', col.speedometer.track);
    speedo.style.setProperty('--number', col.speedometer.number);
    speedo.style.setProperty('--unit', col.speedometer.unit);
    speedo.style.setProperty('--redline', col.speedometer.redline);
    hud.style.setProperty('--value', col.text.value);
    hud.style.setProperty('--label', col.text.label);
    hud.style.setProperty('--warning', col.text.warning);
    hud.style.setProperty('--panel-back', col.panel.back);
    hud.style.setProperty('--border', col.panel.border);
    hud.style.setProperty('--margin', c.margin + 'px');
    rings.dataset.pos = c.status_position;
    wallet.dataset.pos = c.wallet_position;
    speedo.dataset.pos = c.speedo_position;
    speedo.style.setProperty('--oy', (c.speedo_offset_y || 0) + 'px');
    hud.classList.toggle('no-labels', !c.show_labels);
    hud.classList.toggle('no-values', !c.show_values);
    $('unit').textContent = c.unit === 'kmh' ? 'km/h' : 'mph';
    resize();
    render();
  }

  function drawSpeed() {
    shown += (target - shown) * 0.18;
    if (Math.abs(target - shown) < 0.5) shown = target;
    const share = Math.max(0.0001, Math.min(1, shown / config.max_speed));
    $('dfill').setAttribute('d', arc(share));
    speedo.classList.toggle('redline', share >= 0.85);
    $('speed').textContent = Math.round(shown);
    frame = shown === target ? 0 : requestAnimationFrame(drawSpeed);
  }

  // 100 is a full ring; more (a heal, food, a drink) is shown as 100 with a small +25
  function setNum(el, value) {
    if (el.dataset.v === String(value)) return;
    el.dataset.v = String(value);
    el.textContent = value > 100 ? '100' : String(value);
    if (value > 100) { const s = document.createElement('small'); s.textContent = '+' + (value - 100); el.appendChild(s); }
  }

  function render() {
    if (!config || !state) return;
    hud.classList.toggle('off', !state.visible);
    if (!state.visible) return;
    for (const [key] of ORDER) {
      const el = $('r-' + key);
      if (key === 'armour') el.hidden = !config.show_armour;
      if (key === 'food' || key === 'water') el.hidden = !config.show_needs;
      if (key === 'breath') el.hidden = !state.show_breath;
      const v = Math.max(0, Number(state[key]) || 0);
      el.querySelector('.f').style.strokeDashoffset = C * (1 - Math.min(100, v) / 100);
      setNum(el.querySelector('.num'), v);
      el.classList.toggle('plus', v > 100);
      el.classList.toggle('low', config.low_warning > 0 && v <= config.low_warning && key !== 'armour' && key !== 'breath');
    }
    const money = state.cash != null && state.bank != null;
    wallet.hidden = !money;
    $('cash').textContent = state.cash || '';
    $('bank').textContent = state.bank || '';
    speedo.hidden = !state.show_speed;
    target = state.speed;
    if (!frame) drawSpeed();
  }

  async function loadConfig() {
    try { applyConfig(await msix.request('thelifers.hud.free.ready', {})); }
    catch (e) { setTimeout(loadConfig, 2000); }   // the server or resource is not ready yet
  }

  msix.on('thelifers.hud.free.state', (data) => { state = data; render(); });
  window.addEventListener('resize', resize);
  loadConfig();
})();
