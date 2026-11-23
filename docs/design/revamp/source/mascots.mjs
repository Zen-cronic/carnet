// Mascot drafts as flat SVG in the app's 100 x 112 box, built only from shapes SwiftUI Path can draw
// (lines, quads, cubics, arcs, ellipses, rounded rects). Moods used in the comps: spotted, highlighting, happy.

const INK = '#111111';
const svg = (inner, edge) => `<svg viewBox="-6 -8 112 128" xmlns="http://www.w3.org/2000/svg" style="width:100%;height:100%;overflow:visible">${edge ? `<g style="filter:drop-shadow(0 0 0 #F2F2F2)">` : '<g>'}${inner}</g></svg>`;
const eye = (x, y, rx = 6.5, ry = 8, px = 0, py = 1.5) => `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" fill="#fff" stroke="${INK}" stroke-width="3.5"/><ellipse cx="${x + px}" cy="${y + py}" rx="${rx * 0.5}" ry="${ry * 0.55}" fill="${INK}"/><circle cx="${x + px + 1.2}" cy="${y + py - 1.6}" r="1.1" fill="#fff"/>`;
const bang = (x, y, c) => `<rect x="${x - 3}" y="${y - 14}" width="6" height="13" rx="3" fill="${c}" stroke="${INK}" stroke-width="2.5"/><circle cx="${x}" cy="${y + 4}" r="3.4" fill="${c}" stroke="${INK}" stroke-width="2.5"/>`;
const closedEye = (x, y) => `<path d="M${x - 6} ${y} Q${x} ${y + 6} ${x + 6} ${y}" fill="none" stroke="${INK}" stroke-width="3.5" stroke-linecap="round"/>`;

// A: the eraser ("une gomme"): a white rubber block, worn at one corner, in an orange paper sleeve.
// For the dictionary moment it holds up a blue ink stamp.
export function mascotA(mood, t) {
  const o = `stroke="${INK}" stroke-width="4" stroke-linejoin="round"`;
  let s = '';
  // feet
  s += `<ellipse cx="38" cy="103" rx="8" ry="5" fill="${INK}"/><ellipse cx="62" cy="103" rx="8" ry="5" fill="${INK}"/>`;
  // body, worn top-left corner
  s += `<path d="M32 26 H74 Q84 26 84 36 V90 Q84 100 74 100 H26 Q16 100 16 90 V44 Z" fill="${t.mascotBody}" ${o}/>`;
  // sleeve
  s += `<path d="M16 64 H84 V90 Q84 100 74 100 H26 Q16 100 16 90 Z" fill="${t.action}" ${o}/>`;
  s += `<path d="M24 74 H76 M24 82 H60" stroke="${INK}" stroke-width="2.5" stroke-linecap="round" opacity=".55"/>`;
  if (mood === 'happy') {
    s += closedEye(40, 46) + closedEye(62, 46) + `<path d="M45 55 Q51 61 57 55" fill="none" stroke="${INK}" stroke-width="3.5" stroke-linecap="round"/>`;
  } else {
    s += eye(40, 45, 6, 8, mood === 'highlighting' ? 2 : 0, mood === 'highlighting' ? -1 : 1.5) + eye(61, 45, 6, 8, mood === 'highlighting' ? 2 : 0, mood === 'highlighting' ? -1 : 1.5);
    s += `<ellipse cx="51" cy="57.5" rx="3.2" ry="3.6" fill="${INK}"/>`;
  }
  if (mood === 'spotted') s += `<path d="M33 33 L45 31 M56 31 L68 33" stroke="${INK}" stroke-width="3.5" stroke-linecap="round"/>`;
  // arms
  if (mood === 'highlighting') {
    s += `<path d="M84 70 L96 52" stroke="${INK}" stroke-width="6" stroke-linecap="round"/><path d="M16 72 L8 84" stroke="${INK}" stroke-width="6" stroke-linecap="round"/>`;
    // the stamp: handle, base, blue ink pad edge
    s += `<rect x="90" y="22" width="12" height="16" rx="6" fill="${INK}"/><rect x="94" y="36" width="4" height="8" fill="${INK}"/><rect x="84" y="43" width="24" height="9" rx="2" fill="${t.marker}" ${o}/>`;
  } else {
    s += `<path d="M84 72 L95 62" stroke="${INK}" stroke-width="6" stroke-linecap="round"/><path d="M16 72 L6 82" stroke="${INK}" stroke-width="6" stroke-linecap="round"/>`;
  }
  if (mood === 'spotted') {
    s += bang(98, 30, t.action);
    // eraser crumbs at its feet
    s += `<path d="M86 104 q3 -4 6 0 q-3 3 -6 0Z M93 98 q2 -3 4 0 q-2 2 -4 0Z" fill="${t.mascotBody}" stroke="${INK}" stroke-width="2"/>`;
  }
  return svg(s);
}

// B: the ink drop again, now in French school blue ink, holding a fountain-pen nib.
// For the dictionary moment it holds up the lime highlighter.
export function mascotB(mood, t, dark) {
  const edge = dark ? `stroke="#F2F2F2" stroke-width="9"` : '';
  const drop = 'M50 12 C60 34 82 50 82 75 A32 30 0 0 1 18 75 C18 50 40 34 50 12 Z';
  const curl = mood === 'spotted' ? 'M50 12 Q54 2 60 5' : 'M50 12 Q56 0 63 6 Q66 12 58 14';
  let s = '';
  if (dark) s += `<path d="${drop}" fill="none" ${edge}/><path d="${curl}" fill="none" stroke="#F2F2F2" stroke-width="10" stroke-linecap="round"/>`;
  s += `<ellipse cx="38" cy="103" rx="8" ry="5" fill="${INK}"/><ellipse cx="62" cy="103" rx="8" ry="5" fill="${INK}"/>`;
  s += `<path d="${drop}" fill="${t.mascotBody}" stroke="${INK}" stroke-width="4" stroke-linejoin="round"/>`;
  s += `<path d="${curl}" fill="none" stroke="${INK}" stroke-width="5" stroke-linecap="round"/>`;
  if (mood === 'happy') s += closedEye(40, 68) + closedEye(60, 68);
  else s += eye(40, 66, 7, 9, mood === 'highlighting' ? 2.5 : 0, mood === 'highlighting' ? -2 : 1.5) + eye(60, 66, 7, 9, mood === 'highlighting' ? 2.5 : 0, mood === 'highlighting' ? -2 : 1.5);
  s += `<path d="M45 82 Q50 86 55 82" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"/>`;
  if (mood === 'highlighting') {
    s += `<path d="M80 78 L94 58" stroke="${INK}" stroke-width="6" stroke-linecap="round"/><path d="M20 80 L10 92" stroke="${INK}" stroke-width="6" stroke-linecap="round"/>`;
    s += `<rect x="86" y="18" width="14" height="38" rx="4" fill="${t.marker}" stroke="${INK}" stroke-width="3.5"/><path d="M88 18 L90 8 H96 L98 18 Z" fill="${INK}"/>`;
  } else {
    s += `<path d="M80 78 L93 64" stroke="${INK}" stroke-width="6" stroke-linecap="round"/><path d="M20 80 L9 90" stroke="${INK}" stroke-width="6" stroke-linecap="round"/>`;
    // fountain-pen nib on a short black section: a pointed shield with a slit and a breather hole
    s += `<rect x="90" y="56" width="10" height="16" rx="3" fill="${INK}" transform="rotate(25 95 64)"/><path d="M93 56 Q92 46 101 34 Q108 44 103 58 Z" fill="#D9D9D9" stroke="${INK}" stroke-width="3" stroke-linejoin="round"/><path d="M101 36 L99 48" stroke="${INK}" stroke-width="1.8"/><circle cx="99" cy="49.5" r="1.8" fill="${INK}"/>`;
  }
  if (mood === 'spotted') s += bang(78, 22, t.action === '#2F62F0' ? '#84A9FF' : t.action);
  return svg(s);
}

// C: a garden snail ("un escargot") with a green shell. Its eye stalks carry the mood: straight up at a
// mistake, drooping asleep. For the dictionary moment it carries a sky-blue tab on its shell.
export function mascotC(mood, t, dark) {
  let s = '';
  const stalkTop = mood === 'spotted' ? [[22, 12], [42, 10]] : mood === 'happy' ? [[18, 22], [40, 20]] : [[20, 18], [40, 14]];
  // body and foot
  s += `<path d="M12 100 Q8 92 18 88 Q20 74 20 62 Q20 46 33 46 Q46 46 46 62 L46 84 Q72 86 94 93 Q104 98 96 103 Q56 106 12 100 Z" fill="${t.mascotBody}" stroke="${INK}" stroke-width="4" stroke-linejoin="round"/>`;
  // stalks
  for (const [x, y] of stalkTop) s += `<path d="M${x < 30 ? 28 : 34} 46 L${x} ${y + 6}" stroke="${INK}" stroke-width="4" stroke-linecap="round"/>`;
  if (mood === 'happy') s += stalkTop.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="7" fill="#fff" stroke="${INK}" stroke-width="3.5"/>` + `<path d="M${x - 4} ${y} Q${x} ${y + 4} ${x + 4} ${y}" fill="none" stroke="${INK}" stroke-width="2.6" stroke-linecap="round"/>`).join('');
  else s += stalkTop.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="7.5" fill="#fff" stroke="${INK}" stroke-width="3.5"/><circle cx="${x + (mood === 'highlighting' ? 2 : 0.5)}" cy="${y + (mood === 'highlighting' ? -1.5 : 1)}" r="3.6" fill="${INK}"/>`).join('');
  s += `<path d="M26 66 Q31 71 36 66" fill="none" stroke="${INK}" stroke-width="3.2" stroke-linecap="round"/>`;
  // shell and spiral
  s += `<circle cx="68" cy="64" r="28" fill="${t.action}" stroke="${INK}" stroke-width="4"/>`;
  s += `<path d="M68 65 A4 4 0 0 1 73 61 A9 9 0 0 1 65 74 A14 14 0 0 1 55 58 A19 19 0 0 1 84 52" fill="none" stroke="${INK}" stroke-width="3.6" stroke-linecap="round"/>`;
  if (mood === 'highlighting') {
    s += `<path d="M74 35 L78 8" stroke="${INK}" stroke-width="3.5" stroke-linecap="round"/><path d="M78 8 H100 V24 H80 Z" fill="${t.marker}" stroke="${INK}" stroke-width="3.5" stroke-linejoin="round"/>`;
  }
  if (mood === 'spotted') s += bang(54, 14, t.action);
  return svg(s);
}

export const mascots = { A: mascotA, B: mascotB, C: mascotC };
