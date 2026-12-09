'use strict';
/* Goal calculator: BMR (Mifflin-St Jeor) x activity = TDEE, adjusted for weight goal, split into macros.
   Uses globals from app.js: state, save, renderGoals, renderLog, showView, toast, $, fmt. */

const ACTIVITY = [
  { id: 'sedentary', label: 'Sedentary (desk job, little exercise)', factor: 1.2 },
  { id: 'light',     label: 'Lightly active (exercise 1–3 days/week)', factor: 1.375 },
  { id: 'moderate',  label: 'Moderately active (exercise 3–5 days/week)', factor: 1.55 },
  { id: 'very',      label: 'Very active (hard exercise 6–7 days/week)', factor: 1.725 },
  { id: 'extra',     label: 'Extra active (physical job + training)', factor: 1.9 },
];
const WEIGHT_GOALS = [
  { id: 'loss-xl',  label: 'Fast loss (−1,000 kcal/day)', delta: -1000 },
  { id: 'loss',     label: 'Loss (−500 kcal/day)', delta: -500 },
  { id: 'loss-m',   label: 'Mild loss (−250 kcal/day)', delta: -250 },
  { id: 'maintain', label: 'Maintain weight', delta: 0 },
  { id: 'gain-m',   label: 'Mild gain (+250 kcal/day)', delta: 250 },
  { id: 'gain',     label: 'Gain (+500 kcal/day)', delta: 500 },
];
// Percent of calories from protein / carbs / fat
const SPLITS = [
  { id: 'balanced', label: 'Balanced (30 / 40 / 30)', p: 30, c: 40, f: 30 },
  { id: 'lowcarb',  label: 'Low carb (35 / 20 / 45)', p: 35, c: 20, f: 45 },
  { id: 'highprot', label: 'High protein (40 / 30 / 30)', p: 40, c: 30, f: 30 },
  { id: 'lowfat',   label: 'Low fat (30 / 50 / 20)', p: 30, c: 50, f: 20 },
  { id: 'keto',     label: 'Keto (25 / 5 / 70)', p: 25, c: 5, f: 70 },
];
const KCAL_PER_G = { p: 4, c: 4, f: 9 };
const LB_PER_KG = 2.20462, CM_PER_IN = 2.54;
const KCAL_PER_KG_FAT = 7700, KCAL_PER_LB_FAT = 3500;

const DEFAULT_PROFILE = {
  sex: 'male', units: 'metric', age: 35, weightKg: 75, heightCm: 175,
  activity: 'sedentary', goal: 'maintain', split: 'balanced',
};

/** Pure calculation, also used by tests. */
function calcGoals(pr) {
  const act = ACTIVITY.find(a => a.id === pr.activity) || ACTIVITY[0];
  const goal = WEIGHT_GOALS.find(g => g.id === pr.goal) || WEIGHT_GOALS[3];
  const split = SPLITS.find(s => s.id === pr.split) || SPLITS[0];
  const bmr = 10 * pr.weightKg + 6.25 * pr.heightCm - 5 * pr.age + (pr.sex === 'male' ? 5 : -161);
  const tdee = bmr * act.factor;
  const target = Math.round(tdee + goal.delta);
  const grams = {
    p: Math.round(target * split.p / 100 / KCAL_PER_G.p),
    c: Math.round(target * split.c / 100 / KCAL_PER_G.c),
    f: Math.round(target * split.f / 100 / KCAL_PER_G.f),
  };
  return {
    bmr: Math.round(bmr), tdee: Math.round(tdee), target, delta: goal.delta, split, grams,
    fiber: Math.round(target / 1000 * 14),
    floor: pr.sex === 'male' ? 1500 : 1200,
  };
}

/* ---------- UI ---------- */
(function initCalculator() {
  const root = $('#calc');
  if (!root) return;
  state.profile = { ...DEFAULT_PROFILE, ...(state.profile || {}) };
  const pr = state.profile;

  const fill = (sel, list) => { $(sel).innerHTML = list.map(o => `<option value="${o.id}">${o.label}</option>`).join(''); };
  fill('#c-activity', ACTIVITY);
  fill('#c-goal', WEIGHT_GOALS);
  fill('#c-split', SPLITS);

  const age = $('#c-age'), weight = $('#c-weight'), height = $('#c-height');
  const COLORS = { p: 'var(--p)', c: 'var(--c)', f: 'var(--f)' };
  const NAMES = { p: 'Protein', c: 'Carbohydrates', f: 'Fat' };

  function setSliderRanges() {
    if (pr.units === 'metric') {
      Object.assign(weight, { min: 35, max: 200 });
      weight.value = Math.round(pr.weightKg);
      Object.assign(height, { min: 120, max: 220 });
      height.value = Math.round(pr.heightCm);
    } else {
      Object.assign(weight, { min: 80, max: 440 });
      weight.value = Math.round(pr.weightKg * LB_PER_KG);
      Object.assign(height, { min: 48, max: 87 });
      height.value = Math.round(pr.heightCm / CM_PER_IN);
    }
  }

  function render() {
    root.querySelectorAll('.seg').forEach(seg => {
      seg.querySelectorAll('button').forEach(b => b.classList.toggle('on', pr[seg.dataset.field] === b.dataset.v));
    });
    age.value = pr.age;
    $('#c-activity').value = pr.activity;
    $('#c-goal').value = pr.goal;
    $('#c-split').value = pr.split;
    $('#c-age-out').textContent = `${pr.age} yrs`;
    if (pr.units === 'metric') {
      $('#c-weight-out').textContent = `${Math.round(pr.weightKg)} kg`;
      $('#c-height-out').textContent = `${Math.round(pr.heightCm)} cm`;
    } else {
      const inches = Math.round(pr.heightCm / CM_PER_IN);
      $('#c-weight-out').textContent = `${Math.round(pr.weightKg * LB_PER_KG)} lb`;
      $('#c-height-out').textContent = `${Math.floor(inches / 12)}′${inches % 12}″`;
    }
    [age, weight, height].forEach(r => r.style.setProperty('--fill', `${(r.value - r.min) / (r.max - r.min) * 100}%`));

    const r = calcGoals(pr);
    $('#c-target').textContent = fmt(r.target);
    $('#c-bmr').textContent = fmt(r.bmr);
    $('#c-tdee').textContent = fmt(r.tdee);
    $('#c-donut-kcal').textContent = fmt(r.target);
    const delta = $('#c-delta');
    delta.textContent = r.delta === 0 ? 'maintenance' : r.delta < 0 ? `−${fmt(-r.delta)} deficit` : `+${fmt(r.delta)} surplus`;

    const pace = pr.units === 'metric'
      ? `${(Math.abs(r.delta) * 7 / KCAL_PER_KG_FAT).toFixed(2).replace(/0$/, '')} kg/week`
      : `${(Math.abs(r.delta) * 7 / KCAL_PER_LB_FAT).toFixed(1)} lb/week`;
    $('#c-pace').textContent = r.delta === 0 ? 'Eat this much to keep your weight steady.'
      : `${r.delta < 0 ? 'Deficit' : 'Surplus'} of ${fmt(Math.abs(r.delta))} kcal/day (about ${pace} ${r.delta < 0 ? 'loss' : 'gain'}).`;

    $('#c-warn').textContent = r.target < r.floor
      ? `This is below ${fmt(r.floor)} kcal/day, which is hard to get enough nutrients from. Consider a milder goal or talk to a doctor.`
      : '';

    // Donut
    const R = 48, C = 2 * Math.PI * R;
    let offset = 0;
    $('#c-donut').innerHTML = `<circle cx="60" cy="60" r="${R}" fill="none" stroke="var(--line)" stroke-width="14"/>` +
      ['p', 'c', 'f'].map(k => {
        const len = C * r.split[k] / 100;
        const seg = `<circle cx="60" cy="60" r="${R}" fill="none" stroke="${COLORS[k]}" stroke-width="14"
          stroke-dasharray="${Math.max(0, len - 1.5)} ${C}" stroke-dashoffset="${-offset}" transform="rotate(-90 60 60)"/>`;
        offset += len;
        return seg;
      }).join('');
    $('#c-legend').innerHTML = ['p', 'c', 'f'].map(k =>
      `<li><i style="background:${COLORS[k]}"></i><span>${NAMES[k]}</span><b>${r.grams[k]} g</b><small>${r.split[k]}%</small></li>`
    ).join('');
  }

  function commit() { save(); render(); }

  root.querySelectorAll('.seg').forEach(seg => seg.addEventListener('click', ev => {
    const b = ev.target.closest('button');
    if (!b) return;
    pr[seg.dataset.field] = b.dataset.v;
    if (seg.dataset.field === 'units') setSliderRanges();
    commit();
  }));
  age.addEventListener('input', () => { pr.age = +age.value; commit(); });
  weight.addEventListener('input', () => {
    pr.weightKg = pr.units === 'metric' ? +weight.value : +weight.value / LB_PER_KG;
    commit();
  });
  height.addEventListener('input', () => {
    pr.heightCm = pr.units === 'metric' ? +height.value : +height.value * CM_PER_IN;
    commit();
  });
  $('#c-activity').addEventListener('change', ev => { pr.activity = ev.target.value; commit(); });
  $('#c-goal').addEventListener('change', ev => { pr.goal = ev.target.value; commit(); });
  $('#c-split').addEventListener('change', ev => { pr.split = ev.target.value; commit(); });

  $('#c-apply').addEventListener('click', () => {
    const r = calcGoals(pr);
    Object.assign(state.goals, { kcal: r.target, p: r.grams.p, c: r.grams.c, f: r.grams.f, fib: r.fiber });
    save();
    renderGoals();
    renderLog();
    toast(`Goals set: ${fmt(r.target)} kcal/day`);
    closeCalc();
  });

  // Page navigation: Settings -> calculator, with the phone's back button returning to Settings.
  function openCalc() {
    history.pushState({ view: 'calc' }, '');
    showView('calc');
  }
  function closeCalc() {
    if (history.state && history.state.view === 'calc') history.back();
    else showView('settings');
  }
  $('#open-calc').addEventListener('click', openCalc);
  $('#calc-back').addEventListener('click', closeCalc);
  window.addEventListener('popstate', () => {
    if ($('#view-calc').classList.contains('active')) showView('settings');
  });

  setSliderRanges();
  render();
})();
