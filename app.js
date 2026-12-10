'use strict';

/* ---------- Nutrient definitions ---------- */
// key: short key used in QR payload and storage
const NUTRIENTS = [
  { key: 'kcal', label: 'Calories', unit: 'kcal', goal: 2000, aliases: ['calories', 'cal', 'energy'] },
  // aim: 'min' = a goal to reach (glows green), otherwise a limit to stay under (glows amber)
  { key: 'p',    label: 'Protein',  unit: 'g',    goal: 120,  aim: 'min', aliases: ['protein'] },
  { key: 'c',    label: 'Carbs',    unit: 'g',    goal: 230,  aliases: ['carbs', 'carbohydrates', 'carb'] },
  { key: 'f',    label: 'Fat',      unit: 'g',    goal: 70,   aliases: ['fat', 'total_fat'] },
  { key: 'fib',  label: 'Fiber',    unit: 'g',    goal: 30,   aim: 'min', aliases: ['fiber', 'fibre'] },
  { key: 'sug',  label: 'Sugar',    unit: 'g',    goal: 50,   aliases: ['sugar', 'sugars'] },
  { key: 'sf',   label: 'Sat. fat', unit: 'g',    goal: 20,   aliases: ['saturated_fat', 'satfat', 'sat_fat'] },
  { key: 'na',   label: 'Sodium',   unit: 'mg',   goal: 2300, aliases: ['sodium', 'salt_mg'] },
];
const NUT_BY_KEY = Object.fromEntries(NUTRIENTS.map(n => [n.key, n]));
/** CSS classes for a value that reached its goal: green for goals to reach, amber for limits. */
function fullClass(key) { return NUT_BY_KEY[key].aim === 'min' ? 'full good' : 'full'; }
const MEALS = ['Breakfast', 'Lunch', 'Dinner', 'Snack', 'Drink'];
const MEAL_ALIASES = { beverage: 'Drink', drinks: 'Drink', snacks: 'Snack' };
const STORE_KEY = 'nutriscan.v1';
const GOALS_SINCE_START = '0000-01-01';

const CLAUDE_PROMPT = `You are my nutrition logger. Whenever I describe something I ate, estimate its nutrition and give me a QR code for my NutriScan app.

For each meal:
1. Briefly list your assumptions (portion sizes, cooking method).
2. Build ONE line of minified JSON in exactly this format (numbers only, no units, round to whole numbers):
{"v":1,"name":"<short meal name>","meal":"<Breakfast|Lunch|Dinner|Snack|Drink>","kcal":0,"p":0,"c":0,"f":0,"fib":0,"sug":0,"sf":0,"na":0,"items":[{"n":"<food>","q":"<amount>","kcal":0}]}
   p = protein g, c = carbs g, f = fat g, fib = fiber g, sug = sugar g, sf = saturated fat g, na = sodium mg.
   Use "Drink" for a drink on its own (coffee, smoothie, juice, beer); a drink that is part of a meal goes in that meal.
   Add "at":"YYYY-MM-DDTHH:MM" only if I tell you when I ate. Leave out "meal" if unclear.
   Keep it short: at most 8 items and short item names, so the QR code stays easy to scan.
3. Generate a QR code image that encodes that exact JSON string (for example with Python's qrcode library, or an HTML artifact). Use error correction level M and a white margin.
4. Under the QR code, put the same JSON in a code block, so I can copy it with one tap and paste it into the app.

If I correct you ("it was a large portion"), give me a new QR code.`;

/* ---------- State ---------- */
let state = load();
let currentDay = todayKey();
let editingId = null;      // id of entry being edited, or null for new
let pendingSrcHash = null; // hash of scanned payload for duplicate detection
let pendingItems = null;

function load() {
  try {
    const s = JSON.parse(localStorage.getItem(STORE_KEY));
    if (s && Array.isArray(s.entries)) {
      s.goals = { ...defaultGoals(), ...(s.goals || {}) };
      // Goal history: [{ from: 'YYYY-MM-DD', goals }], oldest first. Older saves had only one set of
      // goals; treat it as having applied since the beginning.
      s.goalHistory = Array.isArray(s.goalHistory) && s.goalHistory.length
        ? s.goalHistory.filter(h => h && h.from && h.goals).sort((a, b) => a.from.localeCompare(b.from))
        : [{ from: GOALS_SINCE_START, goals: { ...s.goals } }];
      return s;
    }
  } catch (_) { /* ignore */ }
  return { entries: [], goals: defaultGoals(), goalHistory: [{ from: GOALS_SINCE_START, goals: defaultGoals() }] };
}
function save() { localStorage.setItem(STORE_KEY, JSON.stringify(state)); }
function defaultGoals() { return Object.fromEntries(NUTRIENTS.map(n => [n.key, n.goal])); }

/** Goals that were in effect on a given day (YYYY-MM-DD). */
function goalsFor(day) {
  const h = state.goalHistory;
  let found = h[0];
  for (const entry of h) if (entry.from <= day) found = entry;
  return { ...defaultGoals(), ...(found ? found.goals : state.goals) };
}

/** Change the current goals. The change applies from today on; earlier days keep their goals. */
function setGoals(patch) {
  state.goals = { ...state.goals, ...patch };
  const t = todayKey();
  const h = state.goalHistory.filter(e => e.from !== t);
  const before = h.filter(e => e.from < t).pop();
  // Only record a new entry if today's goals differ from the ones before today.
  if (!before || JSON.stringify(before.goals) !== JSON.stringify(state.goals)) h.push({ from: t, goals: { ...state.goals } });
  state.goalHistory = h.sort((a, b) => a.from.localeCompare(b.from));
  save();
}

/* ---------- Helpers ---------- */
const $ = sel => document.querySelector(sel);
function pad(n) { return String(n).padStart(2, '0'); }
function dayKeyOf(d) { return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`; }
function todayKey() { return dayKeyOf(new Date()); }
function localDateTime(d) { return `${dayKeyOf(d)}T${pad(d.getHours())}:${pad(d.getMinutes())}`; }
function shiftDay(key, delta) {
  const [y, m, d] = key.split('-').map(Number);
  return dayKeyOf(new Date(y, m - 1, d + delta));
}
function fmt(n) { return Math.round(n).toLocaleString(); }
function uid() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 8); }
function esc(s) {
  return String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
function hashStr(s) {
  let h = 5381;
  for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) | 0;
  return (h >>> 0).toString(36);
}
function guessMeal(date) {
  const h = date.getHours();
  if (h >= 4 && h < 11) return 'Breakfast';
  if (h >= 11 && h < 15) return 'Lunch';
  if (h >= 17 && h < 22) return 'Dinner';
  return 'Snack';
}
let toastTimer;
function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove('show'), 2400);
}

/* ---------- Payload parsing ---------- */
// Accepts: a meal object, an array of meals, or {"meals":[...]}. Lenient about key names.
function parsePayload(text) {
  text = String(text).trim();
  // Tolerate text around the JSON (code fences, "Here's your meal:", etc.):
  // take everything from the first { or [ to the last } or ].
  const start = text.search(/[\[{]/);
  const end = Math.max(text.lastIndexOf('}'), text.lastIndexOf(']'));
  if (start < 0 || end < start) throw new Error('No meal data found.');
  let data;
  try { data = JSON.parse(text.slice(start, end + 1)); }
  catch (_) { throw new Error("That doesn't look like valid meal data."); }

  let list = Array.isArray(data) ? data : Array.isArray(data.meals) ? data.meals : [data];
  const meals = list.map(normalizeMeal).filter(Boolean);
  if (!meals.length) throw new Error('No calories or nutrients found in this code.');
  return meals;
}

function num(v) {
  if (typeof v === 'number') return isFinite(v) ? v : NaN;
  if (typeof v === 'string') { const n = parseFloat(v.replace(',', '.')); return isFinite(n) ? n : NaN; }
  return NaN;
}

function normalizeMeal(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const lower = {};
  for (const [k, v] of Object.entries(raw)) lower[k.toLowerCase()] = v;
  // nutrients may also be nested under "n" / "nutrients"
  const nested = (typeof lower.nutrients === 'object' && lower.nutrients) || {};
  for (const [k, v] of Object.entries(nested)) if (!(k.toLowerCase() in lower)) lower[k.toLowerCase()] = v;

  const nut = {};
  let found = 0;
  for (const n of NUTRIENTS) {
    for (const k of [n.key, ...n.aliases]) {
      const v = num(lower[k]);
      if (!isNaN(v)) { nut[n.key] = Math.max(0, v); found++; break; }
    }
  }
  if (!found) return null;

  let at = null;
  const atRaw = lower.at || lower.time || lower.datetime || lower.date;
  if (atRaw) {
    const d = new Date(atRaw);
    if (!isNaN(d)) at = d;
  }
  let meal = lower.meal || lower.type;
  if (typeof meal === 'string') meal = MEAL_ALIASES[meal.toLowerCase()] || meal;
  meal = MEALS.find(m => typeof meal === 'string' && m.toLowerCase() === meal.toLowerCase()) || null;

  let items = Array.isArray(lower.items) ? lower.items.map(it => {
    if (typeof it === 'string') return { n: it };
    if (Array.isArray(it)) return { n: String(it[0] ?? ''), q: it[1] != null ? String(it[1]) : '', kcal: num(it[2]) };
    if (it && typeof it === 'object') return { n: String(it.n ?? it.name ?? ''), q: String(it.q ?? it.qty ?? it.amount ?? ''), kcal: num(it.kcal ?? it.calories) };
    return null;
  }).filter(it => it && it.n).slice(0, 30) : [];

  return {
    name: String(lower.name || lower.title || lower.description || 'Meal').slice(0, 80),
    meal, at, nut, items,
  };
}

/* ---------- Rendering: log ---------- */
function entriesForDay(key) {
  return state.entries.filter(e => e.at.slice(0, 10) === key).sort((a, b) => a.at.localeCompare(b.at));
}

function renderLog() {
  const t = todayKey();
  const label = currentDay === t ? 'Today'
    : currentDay === shiftDay(t, -1) ? 'Yesterday'
    : new Date(currentDay + 'T12:00').toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
  $('#day-label').textContent = label;
  $('#next-day').disabled = currentDay >= t;

  const list = entriesForDay(currentDay);
  const tot = Object.fromEntries(NUTRIENTS.map(n => [n.key, 0]));
  for (const e of list) for (const k in e.nut) if (k in tot) tot[k] += e.nut[k];

  const goals = goalsFor(currentDay);

  // Calorie ring
  const goal = goals.kcal || 1;
  const pct = tot.kcal / goal;
  $('.kcal-ring').classList.toggle('full', pct >= 1);
  drawRing($('#kcal-svg'), pct);
  $('#kcal-total').textContent = fmt(tot.kcal);
  const left = goal - tot.kcal;
  $('#kcal-goal').innerHTML = left >= 0 ? `${fmt(left)} left<br>of ${fmt(goal)}` : `${fmt(-left)} over<br>of ${fmt(goal)}`;

  // Macro bars
  const colors = { p: 'var(--p)', c: 'var(--c)', f: 'var(--f)' };
  $('#macro-bars').innerHTML = ['p', 'c', 'f'].map(k => {
    const n = NUT_BY_KEY[k], g = goals[k] || 1;
    const w = Math.min(100, (tot[k] / g) * 100);
    // Reaching the goal makes the bar glow amber.
    return `<div class="macro${tot[k] >= g ? ' ' + fullClass(k) : ''}"><div class="lbl"><span>${n.label}</span><span>${fmt(tot[k])} / ${fmt(g)} ${n.unit}</span></div>
      <div class="bar"><i style="width:${w}%;background:${colors[k]}"></i></div></div>`;
  }).join('');

  // Other nutrients
  $('#micro-list').innerHTML = ['fib', 'sug', 'sf', 'na'].map(k => {
    const n = NUT_BY_KEY[k];
    const full = goals[k] > 0 && tot[k] >= goals[k];
    return `<div${full ? ` class="${fullClass(k)}"` : ''}><span>${n.label}</span><span>${fmt(tot[k])} / ${fmt(goals[k])} ${n.unit}</span></div>`;
  }).join('');

  // Entries
  $('#entries').innerHTML = list.map(e => {
    const time = new Date(e.at).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' });
    return `<li class="entry" data-id="${e.id}">
      <div class="main">
        <div class="name">${esc(e.name)}</div>
        <div class="meta">${esc(e.meal)} · ${time} · P ${fmt(e.nut.p || 0)} · C ${fmt(e.nut.c || 0)} · F ${fmt(e.nut.f || 0)}</div>
      </div>
      <div class="kcal">${fmt(e.nut.kcal || 0)} <small>kcal</small></div>
    </li>`;
  }).join('');
  $('#empty-msg').style.display = list.length ? 'none' : 'block';
}

/* ---------- Calorie ring ----------
   Activity-ring style: past 100% the ring keeps going for another lap, and the tip
   casts a shadow on the ring below so you can see how far over you are.
   The SVG is rotated -90deg in CSS, so angle 0 here is the top of the ring. */
const RING = { c: 60, r: 52, w: 12 };

function parseHex(str) {
  const m = String(str).trim().match(/^#([0-9a-f]{6})$/i);
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return [n >> 16, (n >> 8) & 255, n & 255];
}
const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const rgb = c => `rgb(${c.join(',')})`;

function drawRing(svg, pct) {
  const { c, r, w } = RING;
  const C = 2 * Math.PI * r;
  const pt = a => [c + r * Math.cos(a), c + r * Math.sin(a)];
  const f2 = n => n.toFixed(2);
  // Gradient colors from CSS: teal -> green normally, deep orange -> amber once the goal is reached.
  const css = getComputedStyle(svg);
  const full = !!svg.closest('.full');
  const A = parseHex(css.getPropertyValue(full ? '--ring-full-a' : '--ring-a')) || [13, 148, 136];
  const B = parseHex(css.getPropertyValue(full ? '--ring-full-b' : '--ring-b')) || [34, 197, 94];
  const tipLight = mix(B, [255, 255, 255], 0.3);

  // An arc from angle a0 to a1 drawn as short segments, colored from c0 to c1 (SVG has no conic gradient).
  const gradArc = (a0, a1, c0, c1) => {
    const n = Math.max(6, Math.ceil((a1 - a0) / (2 * Math.PI) * 120));
    let out = '';
    for (let i = 0; i < n; i++) {
      const s0 = a0 + (a1 - a0) * i / n, s1 = Math.min(a1, a0 + (a1 - a0) * (i + 1) / n + 0.01);
      const [x0, y0] = pt(s0), [x1, y1] = pt(s1);
      out += `<path d="M${f2(x0)},${f2(y0)}A${r},${r} 0 0,1 ${f2(x1)},${f2(y1)}" stroke="${rgb(mix(c0, c1, (i + 0.5) / n))}"/>`;
    }
    return `<g fill="none" stroke-width="${w}">${out}</g>`;
  };
  const cap = (a, col, attrs = '') => { const [x, y] = pt(a); return `<circle cx="${f2(x)}" cy="${f2(y)}" r="${w / 2}" fill="${rgb(col)}" ${attrs}/>`; };
  const sweepMask = len => `<mask id="sweep-mask" maskUnits="userSpaceOnUse" x="0" y="0" width="120" height="120">
      <circle cx="${c}" cy="${c}" r="${r}" fill="none" stroke="#fff" stroke-width="${w + 4}" stroke-dasharray="${len + 1} ${C}" class="sweep"/></mask>`;

  let html = `<circle cx="${c}" cy="${c}" r="${r}" class="ring-bg"/>`;
  let sweepLen = 0, delay = 0;

  if (pct > 0 && pct < 1) {
    const end = 2 * Math.PI * pct;
    sweepLen = C * pct;
    html += `<defs>${sweepMask(sweepLen)}</defs>`
      + cap(0, A)
      + `<g mask="url(#sweep-mask)">${gradArc(0, end, A, B)}</g>`
      + cap(end, B, 'class="tip"');
  } else if (pct >= 1) {
    // First lap: full circle teal -> green. Second lap continues from green to a lighter tint,
    // so the seam at the top is hidden and the lap reads clearly. The tip casts a shadow ahead of it.
    let frac = pct - Math.floor(pct);
    if (pct > 1 && frac < 0.005) frac = 1;
    const end = 2 * Math.PI * frac;
    const tipCol = frac ? tipLight : B;
    const dx = -Math.sin(end) * 2, dy = Math.cos(end) * 2;
    const ro = r + w / 2, ri = r - w / 2;
    sweepLen = C * frac;
    delay = 150;
    html += `<defs>
        <filter id="tip-shadow" x="-1" y="-1" width="3" height="3">
          <feDropShadow dx="${f2(dx)}" dy="${f2(dy)}" stdDeviation="1.8" flood-color="#000" flood-opacity=".5"/>
        </filter>
        <clipPath id="ring-clip"><path clip-rule="evenodd" d="M${c - ro},${c}a${ro},${ro} 0 1,0 ${2 * ro},0a${ro},${ro} 0 1,0 ${-2 * ro},0Z M${c - ri},${c}a${ri},${ri} 0 1,0 ${2 * ri},0a${ri},${ri} 0 1,0 ${-2 * ri},0Z"/></clipPath>
        ${frac ? sweepMask(sweepLen) : ''}
      </defs>`
      + gradArc(0, 2 * Math.PI, A, B)
      + `<g clip-path="url(#ring-clip)" class="tip">${cap(end, tipCol, 'filter="url(#tip-shadow)"')}</g>`
      + (frac ? `<g mask="url(#sweep-mask)">${gradArc(0, end, B, tipLight)}</g>` : '')
      + cap(end, tipCol, 'class="tip"');
  }
  svg.innerHTML = html;

  // Sweep the ring (or its second lap) in, like the watch does.
  if (matchMedia('(prefers-reduced-motion: reduce)').matches || !svg.animate) return;
  const sweep = svg.querySelector('.sweep');
  if (sweep) sweep.animate([{ strokeDashoffset: sweepLen }, { strokeDashoffset: 0 }],
    { duration: 700, easing: 'cubic-bezier(.2,.8,.2,1)', delay, fill: 'backwards' });
  svg.querySelectorAll('.tip').forEach(t =>
    t.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 150, delay: sweep ? 750 + delay : 0, fill: 'backwards' }));
}

/* ---------- Views ---------- */
function showView(name) {
  document.querySelectorAll('.view').forEach(v => v.classList.toggle('active', v.id === 'view-' + name));
  const tab = name === 'calc' ? 'settings' : name;
  document.querySelectorAll('.tab').forEach(t => t.classList.toggle('active', t.dataset.view === tab));
  if (name !== 'scan') stopCamera();
  if (name === 'log') renderLog();
  window.scrollTo(0, 0);
}

/* ---------- Entry dialog ---------- */
const dialog = $('#entry-dialog');
const form = $('#entry-form');

form.meal.innerHTML = MEALS.map(m => `<option>${m}</option>`).join('');
$('#nutrient-fields').innerHTML = NUTRIENTS.map(n =>
  `<label>${n.label} (${n.unit})<input name="${n.key}" type="number" inputmode="decimal" min="0" step="any"></label>`
).join('');

function openDialog(entry, { isNew, srcHash = null } = {}) {
  editingId = isNew ? null : entry.id;
  pendingSrcHash = srcHash;
  pendingItems = entry.items || [];
  dialogIsNew = isNew;
  form.name.value = entry.name;
  form.meal.value = entry.meal;
  form.at.value = entry.at;
  for (const n of NUTRIENTS) form[n.key].value = entry.nut[n.key] != null ? Math.round(entry.nut[n.key] * 10) / 10 : '';

  const items = pendingItems;
  $('#items-preview').innerHTML = items.length
    ? `<h3>Items</h3><ul>${items.map(i => `<li>${esc(i.n)}${i.q ? ` — ${esc(i.q)}` : ''}${isFinite(i.kcal) && i.kcal != null ? ` (${fmt(i.kcal)} kcal)` : ''}</li>`).join('')}</ul>`
    : '';

  // delete button only for existing entries
  const end = form.querySelector('.row.end');
  end.querySelector('.delete-link')?.remove();
  if (!isNew) {
    const del = document.createElement('button');
    del.type = 'button';
    del.className = 'delete-link';
    del.textContent = 'Delete';
    del.onclick = () => {
      if (!confirm('Delete this meal?')) return;
      state.entries = state.entries.filter(e => e.id !== editingId);
      save(); dialog.close(); renderLog(); toast('Deleted');
    };
    end.prepend(del);
  }
  updateDialogTitle();
  dialog.showModal();
}

let dialogIsNew = true;
// Title shows which day the meal goes to, e.g. "Add meal · Yesterday".
function updateDialogTitle() {
  const day = (form.at.value || '').slice(0, 10);
  const t = todayKey();
  const label = !day || day === t ? '' : day === shiftDay(t, -1) ? 'Yesterday'
    : new Date(day + 'T12:00').toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
  $('#dialog-title').textContent = (dialogIsNew ? 'Add meal' : 'Edit meal') + (label ? ` · ${label}` : '');
}
form.at.addEventListener('input', updateDialogTitle);

form.addEventListener('submit', ev => {
  if (ev.submitter?.value !== 'save') return;
  const nut = {};
  for (const n of NUTRIENTS) {
    const v = num(form[n.key].value);
    if (!isNaN(v)) nut[n.key] = Math.max(0, v);
  }
  const data = {
    name: form.name.value.trim() || 'Meal',
    meal: form.meal.value,
    at: form.at.value,
    nut,
    items: pendingItems || [],
  };
  if (editingId) {
    const e = state.entries.find(x => x.id === editingId);
    Object.assign(e, data);
    toast('Saved');
  } else {
    state.entries.push({ id: uid(), src: pendingSrcHash, ...data });
    toast(`Logged ${fmt(nut.kcal || 0)} kcal`);
  }
  save();
  currentDay = data.at.slice(0, 10);
  showView('log');
});

$('#entries').addEventListener('click', ev => {
  const li = ev.target.closest('.entry');
  if (!li) return;
  const e = state.entries.find(x => x.id === li.dataset.id);
  if (e) openDialog(e, { isNew: false });
});

/* ---------- Handling scanned data ---------- */
let handling = false;
function handleScanText(text, onError = msg => setStatus(msg, true)) {
  if (handling) return false;
  let meals;
  try { meals = parsePayload(text); }
  catch (err) { onError(err.message); return false; }

  handling = true;
  stopCamera();
  const srcHash = hashStr(text.trim());
  const dup = state.entries.find(e => e.src === srcHash);
  if (dup && !confirm(`You already logged "${dup.name}" from this code. Log it again?`)) {
    handling = false;
    setStatus('Skipped: already logged.');
    return true;
  }

  const now = defaultMealTime();
  if (meals.length === 1) {
    const m = meals[0];
    const at = m.at || now;
    openDialog({ name: m.name, meal: m.meal || guessMeal(at), at: localDateTime(at), nut: m.nut, items: m.items }, { isNew: true, srcHash });
  } else {
    // Several meals in one code: log them all directly.
    for (const m of meals) {
      const at = m.at || now;
      state.entries.push({ id: uid(), src: srcHash, name: m.name, meal: m.meal || guessMeal(at), at: localDateTime(at), nut: m.nut, items: m.items });
    }
    save();
    currentDay = localDateTime(meals[0].at || now).slice(0, 10);
    showView('log');
    toast(`Logged ${meals.length} meals`);
  }
  setStatus('');
  handling = false;
  return true;
}

/**
 * When a scanned/pasted meal has no time: use now, unless the Log is showing a past day,
 * in which case use that day at the current clock time. Between midnight and 4 AM that would
 * put it in the small hours, so use 9 PM instead (logging last night's dinner late).
 */
function defaultMealTime() {
  const now = new Date();
  if (currentDay >= todayKey()) return now;
  const [y, m, d] = currentDay.split('-').map(Number);
  const lateNight = now.getHours() < 4;
  return new Date(y, m - 1, d, lateNight ? 21 : now.getHours(), lateNight ? 0 : now.getMinutes());
}

function setStatus(msg, isErr = false) {
  const s = $('#scan-status');
  s.textContent = msg;
  s.classList.toggle('err', isErr);
}

/* ---------- Camera scanning ---------- */
const video = $('#video');
let stream = null;
let scanTimer = null;
let detector = null;
const work = document.createElement('canvas');
const wctx = work.getContext('2d', { willReadFrequently: true });

async function getDetector() {
  if (detector !== null) return detector;
  detector = false;
  try {
    if ('BarcodeDetector' in window) {
      const formats = await BarcodeDetector.getSupportedFormats();
      if (formats.includes('qr_code')) detector = new BarcodeDetector({ formats: ['qr_code'] });
    }
  } catch (_) { detector = false; }
  return detector;
}

async function startCamera() {
  if (!navigator.mediaDevices?.getUserMedia) {
    setStatus('Camera not available here. Use "From image" or paste the data.', true);
    return;
  }
  try {
    stream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 1280 } },
      audio: false,
    });
  } catch (err) {
    setStatus(err.name === 'NotAllowedError'
      ? 'Camera permission denied. Allow it in your browser settings, or use "From image".'
      : 'Could not start the camera: ' + err.message, true);
    return;
  }
  video.srcObject = stream;
  await video.play().catch(() => {});
  $('#video-wrap').classList.add('live');
  $('#cam-toggle').textContent = 'Stop camera';
  setStatus('Point at the QR code…');
  await getDetector();
  scanTimer = setInterval(scanFrame, 200);
}

function stopCamera() {
  clearInterval(scanTimer);
  scanTimer = null;
  if (stream) stream.getTracks().forEach(t => t.stop());
  stream = null;
  video.srcObject = null;
  $('#video-wrap').classList.remove('live');
  $('#cam-toggle').textContent = 'Start camera';
}

let scanning = false;
async function scanFrame() {
  if (scanning || !stream || video.readyState < 2) return;
  scanning = true;
  try {
    let text = null;
    if (detector) {
      const codes = await detector.detect(video);
      if (codes.length) text = codes[0].rawValue;
    } else {
      const vw = video.videoWidth, vh = video.videoHeight;
      const scale = Math.min(1, 800 / Math.max(vw, vh));
      work.width = Math.round(vw * scale);
      work.height = Math.round(vh * scale);
      wctx.drawImage(video, 0, 0, work.width, work.height);
      const img = wctx.getImageData(0, 0, work.width, work.height);
      const code = jsQR(img.data, img.width, img.height, { inversionAttempts: 'dontInvert' });
      if (code) text = code.data;
    }
    if (text) {
      if (navigator.vibrate) navigator.vibrate(60);
      handleScanText(text);
    }
  } catch (_) { /* keep scanning */ }
  scanning = false;
}

$('#cam-toggle').addEventListener('click', () => (stream ? stopCamera() : startCamera()));

/* ---------- Decode from image file ---------- */
async function decodeImageFile(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    const det = await getDetector();
    if (det) {
      try {
        const codes = await det.detect(img);
        if (codes.length) return codes[0].rawValue;
      } catch (_) { /* fall through to jsQR */ }
    }
    const max = Math.max(img.naturalWidth, img.naturalHeight);
    for (const target of [1000, 1600, 600, max]) {
      const scale = Math.min(1, target / max);
      work.width = Math.max(1, Math.round(img.naturalWidth * scale));
      work.height = Math.max(1, Math.round(img.naturalHeight * scale));
      wctx.fillStyle = '#fff';
      wctx.fillRect(0, 0, work.width, work.height);
      wctx.drawImage(img, 0, 0, work.width, work.height);
      const data = wctx.getImageData(0, 0, work.width, work.height);
      const code = jsQR(data.data, data.width, data.height, { inversionAttempts: 'attemptBoth' });
      if (code) return code.data;
    }
    return null;
  } finally {
    URL.revokeObjectURL(url);
  }
}

$('#file-input').addEventListener('change', async ev => {
  const file = ev.target.files[0];
  ev.target.value = '';
  if (!file) return;
  setStatus('Reading image…');
  try {
    const text = await decodeImageFile(file);
    if (!text) { setStatus('No QR code found in that image. Try cropping closer to the code.', true); return; }
    handleScanText(text);
  } catch (err) {
    setStatus('Could not read that image.', true);
  }
});

/* ---------- Paste meal from clipboard (Log screen) ---------- */
function openPasteFallback(msg) {
  showView('scan');
  const box = $('#paste-input');
  box.closest('details').open = true;
  box.focus();
  toast(msg);
}
$('#paste-meal').addEventListener('click', async () => {
  if (!navigator.clipboard?.readText) {
    openPasteFallback('Paste the meal data here');
    return;
  }
  let text;
  try { text = await navigator.clipboard.readText(); }
  catch (_) {
    // Permission refused or the paste prompt was dismissed.
    openPasteFallback("Couldn't read the clipboard. Paste the meal data here.");
    return;
  }
  if (!text || !text.trim()) {
    toast('Clipboard is empty. In Claude, tap copy on the meal data first.');
    return;
  }
  handleScanText(text, msg => toast(`${msg} Copy the code block from Claude and try again.`));
});

$('#paste-btn').addEventListener('click', () => {
  const text = $('#paste-input').value;
  if (!text.trim()) return;
  if (handleScanText(text)) $('#paste-input').value = '';
});

/* ---------- Settings ---------- */
function renderGoals() {
  $('#goals-form').innerHTML = NUTRIENTS.map(n =>
    `<label>${n.label} (${n.unit})<input name="${n.key}" type="number" inputmode="decimal" min="0" step="any" value="${state.goals[n.key]}"></label>`
  ).join('');
}
$('#goals-form').addEventListener('change', ev => {
  const v = num(ev.target.value);
  if (!isNaN(v) && v > 0) { setGoals({ [ev.target.name]: v }); toast('Goal updated from today on'); }
  else ev.target.value = state.goals[ev.target.name];
});

$('#prompt-text').textContent = CLAUDE_PROMPT;
$('#copy-prompt').addEventListener('click', async () => {
  try { await navigator.clipboard.writeText(CLAUDE_PROMPT); toast('Prompt copied'); }
  catch (_) {
    const r = document.createRange(); r.selectNodeContents($('#prompt-text'));
    const s = getSelection(); s.removeAllRanges(); s.addRange(r);
    toast('Select and copy the text above');
  }
});

function download(name, text, type) {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([text], { type }));
  a.download = name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
$('#export-json').addEventListener('click', () => {
  download(`nutriscan-backup-${todayKey()}.json`, JSON.stringify(state, null, 2), 'application/json');
});
$('#export-csv').addEventListener('click', () => {
  const head = ['date', 'time', 'meal', 'name', ...NUTRIENTS.map(n => `${n.key}_${n.unit}`)];
  const q = v => /[",\n]/.test(v) ? `"${String(v).replace(/"/g, '""')}"` : v;
  const rows = [...state.entries].sort((a, b) => a.at.localeCompare(b.at)).map(e =>
    [e.at.slice(0, 10), e.at.slice(11, 16), e.meal, e.name, ...NUTRIENTS.map(n => e.nut[n.key] ?? '')].map(v => q(String(v))).join(','));
  download(`nutriscan-${todayKey()}.csv`, [head.join(','), ...rows].join('\n'), 'text/csv');
});
$('#import-file').addEventListener('change', async ev => {
  const file = ev.target.files[0];
  ev.target.value = '';
  if (!file) return;
  try {
    const data = JSON.parse(await file.text());
    if (!Array.isArray(data.entries)) throw new Error();
    const ids = new Set(state.entries.map(e => e.id));
    const fresh = data.entries.filter(e => e && e.id && e.at && e.nut && !ids.has(e.id));
    state.entries.push(...fresh);
    if (Array.isArray(data.goalHistory)) {
      // Add goal periods from the backup for start dates this device doesn't have.
      const have = new Set(state.goalHistory.map(h => h.from));
      const add = data.goalHistory.filter(h => h && h.from && h.goals && !have.has(h.from));
      state.goalHistory = [...state.goalHistory, ...add].sort((a, b) => a.from.localeCompare(b.from));
    } else if (data.goals) {
      setGoals(data.goals);
    }
    if (data.profile) { Object.assign(state.profile, data.profile); }
    save(); renderGoals(); renderLog();
    toast(`Imported ${fresh.length} meals`);
  } catch (_) {
    toast('That file is not a NutriScan backup');
  }
});
$('#clear-all').addEventListener('click', () => {
  if (!confirm('Delete ALL logged meals and goals from this device? This cannot be undone.')) return;
  localStorage.removeItem(STORE_KEY);
  location.reload();
});

/* ---------- Navigation ---------- */
document.querySelectorAll('.tab').forEach(t => t.addEventListener('click', () => showView(t.dataset.view)));
$('#prev-day').addEventListener('click', () => { currentDay = shiftDay(currentDay, -1); renderLog(); });
$('#next-day').addEventListener('click', () => { if (currentDay < todayKey()) { currentDay = shiftDay(currentDay, 1); renderLog(); } });
$('#day-label').addEventListener('click', () => { currentDay = todayKey(); renderLog(); });
document.addEventListener('visibilitychange', () => { if (document.hidden) stopCamera(); });

/* ---------- Init ---------- */
renderGoals();
renderLog();
if ('serviceWorker' in navigator && location.protocol !== 'file:') {
  navigator.serviceWorker.register('sw.js').catch(() => {});
}
