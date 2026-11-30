// Draws the ink-drop mascot as SVG files for the website.
// A line-for-line port of the app's own drawing (ios/Carnet/Design/InkDrop.swift and the
// MascotPiece helpers in ios/Carnet/Design/Mascot.swift), at full size and still (time 0).
// Run: node site/tools/draw-mascot.mjs [outDir]   (writes <outDir or site/assets/mascot>/<mood>.svg,
// plus listen.svg: the idle drop wearing the Listen tab's headphones)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = process.argv[2] ? path.resolve(process.argv[2]) : path.join(here, '..', 'assets', 'mascot');

// MascotPiece's colours: blue ink for the drop (brighter on the dark desk), a black fountain pen with
// a steel nib, and the lime highlighter.
const C = {
  ink: '#111111', white: '#FFFFFF', pen: '#1A4BDB', penDark: '#2F62F0', penMarkDark: '#4F8BFF',
  nibSteel: '#D9D9D9', highlighter: '#CFF24A', edge: '#F2F2F2',
};
const f = (n) => +n.toFixed(2);
const pt = (x, y) => ({ x, y });

// Pieces: { d, fill, stroke?, width?, under, over, silhouette, darkFill, transform }
// A "line" piece is a stroked centre line (the app fills the stroked outline; same pixels).
const piece = (o) => ({ under: 0, over: 0, silhouette: true, darkFill: null, transform: '', ...o });
const line = (points, width) => ({ d: 'M' + points.map((p) => `${f(p.x)} ${f(p.y)}`).join(' L'), width });
const dotD = (c, r) => `M${f(c.x - r)} ${f(c.y)} a${f(r)} ${f(r)} 0 1 0 ${f(2 * r)} 0 a${f(r)} ${f(r)} 0 1 0 ${f(-2 * r)} 0Z`;
const ellipseD = (x, y, w, h) => `M${f(x)} ${f(y + h / 2)} a${f(w / 2)} ${f(h / 2)} 0 1 0 ${f(w)} 0 a${f(w / 2)} ${f(h / 2)} 0 1 0 ${f(-w)} 0Z`;
const rrectD = (x, y, w, h, r) => {
  r = Math.min(r, w / 2, h / 2);
  return `M${f(x + r)} ${f(y)} H${f(x + w - r)} A${f(r)} ${f(r)} 0 0 1 ${f(x + w)} ${f(y + r)} V${f(y + h - r)} A${f(r)} ${f(r)} 0 0 1 ${f(x + w - r)} ${f(y + h)} H${f(x + r)} A${f(r)} ${f(r)} 0 0 1 ${f(x)} ${f(y + h - r)} V${f(y + r)} A${f(r)} ${f(r)} 0 0 1 ${f(x + r)} ${f(y)}Z`;
};
const placed = (p, a, s) => `translate(${f(p.x)} ${f(p.y)}) rotate(${f(a)}) scale(${s})`;
const rot = (p, deg, o) => {
  const r = (deg * Math.PI) / 180, dx = p.x - o.x, dy = p.y - o.y;
  return pt(o.x + dx * Math.cos(r) - dy * Math.sin(r), o.y + dx * Math.sin(r) + dy * Math.cos(r));
};

function shape(mood) {
  const base = { tip: pt(50, 14), curl: 1, dir: 1, center: pt(50, 76), radius: { w: 31, h: 30 }, lean: 0 };
  switch (mood) {
    case 'writing': return { ...base, lean: 3 };
    case 'thinking': return { ...base, tip: pt(50, 16), curl: 2 };
    case 'happy': return { ...base, tip: pt(50, 12), curl: 0.8 };
    case 'spotted': return { ...base, tip: pt(50, 8), curl: 0.7 };
    case 'highlighting': return { ...base, tip: pt(50, 9), curl: 0.7 };
    case 'asleep': return { ...base, tip: pt(42, 36), curl: 1.2, dir: -1, center: pt(50, 80), radius: { w: 33, h: 27 } };
    case 'failed': return { ...base, tip: pt(46, 26), curl: 1.2, dir: -1, center: pt(50, 82), radius: { w: 32, h: 25 }, lean: -9 };
    default: return base;
  }
}

function dropD(s) {
  const t = s.tip, c = s.center, rx = s.radius.w, ry = s.radius.h, rise = c.y - t.y;
  return `M${f(t.x)} ${f(t.y)} C${f(t.x + 0.22 * rx)} ${f(t.y + 0.42 * rise)} ${f(c.x + rx)} ${f(c.y - 0.8 * ry)} ${f(c.x + rx)} ${f(c.y)}`
    + ` C${f(c.x + rx)} ${f(c.y + 0.56 * ry)} ${f(c.x + 0.56 * rx)} ${f(c.y + ry)} ${f(c.x)} ${f(c.y + ry)}`
    + ` C${f(c.x - 0.56 * rx)} ${f(c.y + ry)} ${f(c.x - rx)} ${f(c.y + 0.56 * ry)} ${f(c.x - rx)} ${f(c.y)}`
    + ` C${f(c.x - rx)} ${f(c.y - 0.8 * ry)} ${f(t.x - 0.22 * rx)} ${f(t.y + 0.42 * rise)} ${f(t.x)} ${f(t.y)}Z`;
}

function curlD(s) {
  const k = s.curl, d = s.dir, t = s.tip;
  return `M${f(t.x)} ${f(t.y + 2)} C${f(t.x)} ${f(t.y - 4 * k)} ${f(t.x + d * 3 * k)} ${f(t.y - 6 * k)} ${f(t.x + d * 7 * k)} ${f(t.y - 5 * k)}`
    + ` Q${f(t.x + d * 11 * k)} ${f(t.y - 2 * k)} ${f(t.x + d * 6 * k)} ${f(t.y + 1.5 * k)}`;
}

// A black fountain pen, nib down at angle 0: barrel, a short grip, and a steel nib with its slit and
// breather hole. The holding hand is drawn over it.
function pen(hand, angle, scale = 1, handFill = C.ink, handRadius = 4.5) {
  const tf = placed(hand, angle, scale);
  const out = [
    piece({ d: rrectD(-4, -30, 8, 28, 4), fill: C.ink, transform: tf }),
    piece({ d: rrectD(-3.2, -4, 6.4, 6, 1.5), fill: C.ink, transform: tf }),
    piece({ d: 'M-3.6 2 Q-3.8 8.5 0 13 Q3.8 8.5 3.6 2Z', fill: C.nibSteel, over: 2, transform: tf }),
  ];
  if (scale <= 1) {
    out.push(piece({ d: 'M0 6.4 L0 12', width: 1.3, fill: C.ink, silhouette: false, transform: tf }));
    out.push(piece({ d: dotD(pt(0, 5.6), 1.3), fill: C.ink, silhouette: false, transform: tf }));
  }
  if (handFill) out.push(piece({ d: dotD(hand, handRadius), fill: handFill, under: handFill === C.ink ? 0 : 5 }));
  return out;
}

function highlighter(hand, angle, scale = 1) {
  const tf = placed(hand, angle, scale);
  return [
    piece({ d: rrectD(-6, -26, 12, 28, 3), fill: C.highlighter, over: 2.2, transform: tf }),
    piece({ d: rrectD(-5, 2, 10, 4, 1), fill: C.ink, transform: tf }),
    piece({ d: 'M-3.5 6 L3.5 6 L3.5 10 L-3.5 13Z', fill: C.highlighter, over: 2, transform: tf }),
    piece({ d: dotD(hand, 4.5), fill: C.ink }),
  ];
}

const bang = (o, s = 1) => {
  const w = 6.5 * s;
  return [
    piece({ d: rrectD(o.x, o.y, w, 18 * s, w / 2), fill: C.pen, silhouette: false, darkFill: C.penMarkDark }),
    piece({ d: ellipseD(o.x, o.y + 21 * s, w, w), fill: C.pen, silhouette: false, darkFill: C.penMarkDark }),
  ];
};
const thoughtDots = (pts) => [2.8, 3.6, 4.4].map((r, i) => piece({ d: dotD(pts[i], r), fill: C.ink, silhouette: false, darkFill: C.edge }));
// Headphones for the Listen tab: a band over the top of the drop and a cup on each side.
const headphones = () => [
  piece({ d: 'M17 70 Q50 6 83 70', width: 5, fill: C.ink }),
  piece({ d: rrectD(9, 64, 13, 24, 5), fill: C.ink }),
  piece({ d: rrectD(78, 64, 13, 24, 5), fill: C.ink }),
  piece({ d: rrectD(18, 68, 4, 16, 2), fill: C.nibSteel, silhouette: false }),
  piece({ d: rrectD(78, 68, 4, 16, 2), fill: C.nibSteel, silhouette: false }),
];
const sleepMarks = (o, s = 1) => {
  const z = (p, size) => ({ ...line([p, pt(p.x + size, p.y), pt(p.x, p.y + size), pt(p.x + size, p.y + size)], 2.6 * s) });
  return [
    piece({ ...z(o, 7 * s), fill: C.ink, silhouette: false, darkFill: C.edge }),
    piece({ ...z(pt(o.x + 10 * s, o.y - 12 * s), 9 * s), fill: C.ink, silhouette: false, darkFill: C.edge }),
  ];
};

function hands(mood) {
  const raised = mood === 'happy' || mood === 'highlighting';
  const holding = { spotted: pt(90, 56), highlighting: pt(90, 56), writing: pt(90, 96), happy: pt(84, 92) }[mood] || pt(84, 86);
  return { holding, other: raised ? pt(11, 70) : pt(13, 94) };
}

function face(mood, s) {
  const W = C.white, ink = C.ink, eyeY = s.center.y - 4;
  const eyes = [pt(s.center.x - 10.5, eyeY), pt(s.center.x + 10.5, eyeY)];
  const out = [];
  const arc = (d, w) => out.push(piece({ d, width: w, fill: W, silhouette: false }));
  if (mood === 'happy') for (const c of eyes) arc(`M${f(c.x - 6)} ${f(c.y + 2)} Q${f(c.x)} ${f(c.y - 7)} ${f(c.x + 6)} ${f(c.y + 2)}`, 3.4);
  else if (mood === 'asleep') for (const c of eyes) arc(`M${f(c.x - 6)} ${f(c.y - 1)} Q${f(c.x)} ${f(c.y + 6)} ${f(c.x + 6)} ${f(c.y - 1)}`, 3.4);
  else if (mood === 'failed') for (const c of eyes) arc(`M${f(c.x - 4.5)} ${f(c.y - 4.5)} L${f(c.x + 4.5)} ${f(c.y + 4.5)} M${f(c.x + 4.5)} ${f(c.y - 4.5)} L${f(c.x - 4.5)} ${f(c.y + 4.5)}`, 3.4);
  else {
    const look = { thinking: pt(0, -3.6), writing: pt(2.8, 3.6), highlighting: pt(2.8, -3.2), spotted: pt(0, 0) }[mood] || pt(0.8, 0.8);
    const size = mood === 'spotted' ? { w: 16, h: 19 } : { w: 14, h: 17 };
    for (const c of eyes) {
      out.push(piece({ d: ellipseD(c.x - size.w / 2, c.y - size.h / 2, size.w, size.h), fill: W, silhouette: false }));
      out.push(piece({ d: dotD(pt(c.x + look.x, c.y + look.y), mood === 'spotted' ? 3.6 : 4.2), fill: ink, silhouette: false }));
    }
    if (mood === 'spotted') arc(eyes.map((c) => `M${f(c.x - 6)} ${f(c.y - 14)} Q${f(c.x)} ${f(c.y - 19)} ${f(c.x + 6)} ${f(c.y - 14)}`).join(' '), 3);
  }
  const m = pt(s.center.x, eyeY + 15);
  if (mood === 'happy' || mood === 'highlighting') out.push(piece({ d: `M${f(m.x - 6.5)} ${f(m.y - 2)} Q${f(m.x)} ${f(m.y + 7)} ${f(m.x + 6.5)} ${f(m.y - 2)}Z`, fill: W, silhouette: false }));
  else if (mood === 'spotted') out.push(piece({ d: ellipseD(m.x - 3, m.y - 3, 6, 7), fill: W, silhouette: false }));
  else if (mood === 'failed') arc(`M${f(m.x - 5)} ${f(m.y + 1)} Q${f(m.x)} ${f(m.y - 4)} ${f(m.x + 5)} ${f(m.y + 1)}`, 2.6);
  else if (mood === 'asleep') out.push(piece({ d: ellipseD(m.x - 2.5, m.y - 2, 5, 5), fill: W, silhouette: false }));
  else if (mood === 'thinking') arc(`M${f(m.x - 3)} ${f(m.y)} L${f(m.x + 3)} ${f(m.y)}`, 2.6);
  else arc(`M${f(m.x - 4)} ${f(m.y - 1)} Q${f(m.x)} ${f(m.y + 4)} ${f(m.x + 4)} ${f(m.y - 1)}`, 2.6);
  return out;
}

function pieces(mood) {
  const s = shape(mood);
  const lean = s.lean ? `rotate(${s.lean} 50 108)` : '';
  const L = (p) => ({ ...p, transform: [lean, p.transform].filter(Boolean).join(' ') });
  const leanedPoint = (p) => (s.lean ? rot(p, s.lean, pt(50, 108)) : p);
  const out = [];
  if (mood === 'failed') {
    for (const [x, y, w, h] of [[14, 102, 70, 9], [4, 104, 7, 5], [87, 101, 6, 5]]) out.push(piece({ d: ellipseD(x, y, w, h), fill: C.pen, under: 4, darkFill: C.penDark }));
  }
  // The silhouette: a blue drop with an ink outline, then the curl, arms and feet in ink.
  out.push(L(piece({ d: dropD(s), fill: C.pen, under: 8, darkFill: C.penDark })));
  out.push(L(piece({ d: curlD(s), width: 5, fill: C.ink })));
  const { holding, other } = hands(mood);
  if (mood === 'asleep') {
    out.push(piece({ ...line([pt(22, 86), pt(34, 92)], 6), fill: C.ink }));
    out.push(piece({ ...line([pt(78, 86), pt(66, 92)], 6), fill: C.ink }));
  } else if (mood === 'failed') {
    out.push(L(piece({ ...line([pt(21, 84), pt(15, 98)], 6), fill: C.ink })));
    out.push(L(piece({ ...line([pt(79, 84), pt(85, 98)], 6), fill: C.ink })));
  } else {
    out.push(L(piece({ ...line([pt(21, 82), other], 6), fill: C.ink })));
    out.push(L(piece({ d: dotD(other, 4), fill: C.ink })));
    out.push(L(piece({ ...line([pt(78, 80), holding], 6), fill: C.ink })));
  }
  const feetY = mood === 'asleep' ? 103 : 101;
  for (const x of [34, 53]) out.push(L(piece({ d: ellipseD(x, feetY, 13, 8), fill: C.ink })));
  if (mood === 'asleep') out.push(...sleepMarks(pt(56, 26)));
  else if (mood === 'failed') out.push(...pen(pt(86, 108), -94, 1, null));
  else if (mood === 'highlighting') out.push(...highlighter(leanedPoint(holding), 200));
  else {
    const angle = { writing: -28, happy: 22, spotted: 200, thinking: 12 }[mood] ?? 6;
    out.push(...pen(leanedPoint(holding), angle));
  }
  if (mood === 'thinking') out.push(...thoughtDots([pt(80, 30), pt(88, 20), pt(95, 9)]));
  if (mood === 'spotted') out.push(...bang(pt(14, 8)));
  out.push(...face(mood, s).map((p) => L(p)));
  return out;
}

// Render in the app's order: (dark) light edge around every silhouette piece, ink under-strokes, then fills.
function svg(mood, title, extra = []) {
  const ps = [...pieces(mood), ...extra];
  const tf = (p) => (p.transform ? ` transform="${p.transform}"` : '');
  const cap = ' stroke-linecap="round" stroke-linejoin="round"';
  const edge = ps.filter((p) => p.silhouette).map((p) => {
    const w = (p.width ?? 0) + Math.max(p.under, p.over) + 5;
    return `<path d="${p.d}" fill="none" stroke="${C.edge}" stroke-width="${f(w)}"${cap}${tf(p)}/>`;
  });
  const body = [];
  for (const p of ps) if (p.under > 0) body.push(`<path d="${p.d}" fill="none" stroke="${C.ink}" stroke-width="${p.under}"${cap}${tf(p)}/>`);
  // Pieces with a dark-mode fill get a class per colour: dk-<hex> for fills, dks-<hex> for strokes.
  const darks = new Set();
  for (const p of ps) {
    const dk = p.darkFill ? ` class="${p.width ? 'dks' : 'dk'}-${p.darkFill.slice(1)}"` : '';
    if (p.darkFill) darks.add(`${p.width ? 'dks' : 'dk'}-${p.darkFill.slice(1)}`);
    if (p.width) body.push(`<path${dk} d="${p.d}" fill="none" stroke="${p.fill}" stroke-width="${f(p.width)}"${cap}${tf(p)}/>`);
    else body.push(`<path${dk} d="${p.d}" fill="${p.fill}"${p.over ? ` stroke="${C.ink}" stroke-width="${p.over}"${cap}` : ''}${tf(p)}/>`);
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-5 -5 110 122" role="img"><title>${title}</title>
<style>.edge{display:none}@media (prefers-color-scheme:dark){.edge{display:inline}${[...darks].sort().map((c) => (c.startsWith('dks-') ? `.${c}{stroke:#${c.slice(4)}}` : `.${c}{fill:#${c.slice(3)}}`)).join('')}}</style>
<g class="edge">${edge.join('')}</g>
${body.join('\n')}
</svg>
`;
}

const moods = {
  idle: 'Blue ink drop holding a fountain pen',
  writing: 'Blue ink drop with its fountain pen ready to write',
  thinking: 'Blue ink drop thinking, its tip curled like a question mark',
  happy: 'Blue ink drop smiling with its eyes closed',
  spotted: 'Blue ink drop with wide eyes and a blue exclamation mark',
  highlighting: 'Blue ink drop holding up a lime highlighter',
  asleep: 'Blue ink drop asleep',
  failed: 'Blue ink drop with x eyes, blue ink spilled and pen dropped',
};
fs.mkdirSync(outDir, { recursive: true });
for (const [m, t] of Object.entries(moods)) fs.writeFileSync(path.join(outDir, `${m}.svg`), svg(m, t));
fs.writeFileSync(path.join(outDir, 'listen.svg'), svg('idle', 'Blue ink drop wearing headphones', headphones()));
console.log('wrote', Object.keys(moods).length + 1, 'drawings to', outDir);
