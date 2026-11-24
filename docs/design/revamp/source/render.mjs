// Renders the comps: for each direction, Write result, onboarding welcome and the Dictionary record,
// light and dark, at 390 x 844 (3x), then a board per direction.
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { directions } from './directions.mjs';
import { mascots } from './mascots.mjs';

const OUT = path.resolve(process.argv[2] || './out');
const only = process.argv[3];
fs.mkdirSync(OUT, { recursive: true });

// Icons: three stroke styles, one per direction.
function icon(name, style, c, size = 24) {
  const w = style === 'square' ? 2.4 : style === 'round' ? 2 : 2.6;
  const cap = style === 'square' ? 'square' : 'round';
  const join = style === 'square' ? 'miter' : 'round';
  const fill = style === 'filled' ? c : 'none';
  const a = `fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="${cap}" stroke-linejoin="${join}"`;
  const p = {
    write: `<path d="M5 19 L5.6 15.2 L15.6 5.2 L18.8 8.4 L8.8 18.4 Z" ${a} ${style === 'filled' ? `fill="${c}" fill-opacity=".25"` : ''}/><path d="M13.6 7.2 L16.8 10.4" ${a}/>`,
    speak: `<rect x="9" y="3.5" width="6" height="11" rx="${style === 'square' ? 1 : 3}" ${a} ${style === 'filled' ? `fill="${c}" fill-opacity=".25"` : ''}/><path d="M6 11 Q6 17.5 12 17.5 Q18 17.5 18 11 M12 17.5 V20.5" ${a}/>`,
    listen: `<path d="M4.5 15 V12 Q4.5 4.5 12 4.5 Q19.5 4.5 19.5 12 V15" ${a}/><rect x="4" y="13" width="4" height="6.5" rx="${style === 'square' ? 0.5 : 1.6}" ${a} ${style === 'filled' ? `fill="${c}"` : ''}/><rect x="16" y="13" width="4" height="6.5" rx="${style === 'square' ? 0.5 : 1.6}" ${a} ${style === 'filled' ? `fill="${c}"` : ''}/>`,
    offline: `<path d="M3 13 L21 6 L14 20 L11.5 13.5 Z" ${a} ${style === 'filled' ? `fill="${c}" fill-opacity=".3"` : ''}/>`,
    phone: `<rect x="7" y="3" width="10" height="18" rx="${style === 'square' ? 1 : 2.5}" ${a}/><path d="M10.5 18 H13.5" ${a}/>`,
    check: `<path d="M5 12.5 L10 17 L19 7" ${a}/>`,
    why: `<rect x="4" y="5" width="16" height="11" rx="${style === 'square' ? 1 : 3}" ${a}/><path d="M9 16 L8 20 L13 16" ${a}/>`,
    back: `<path d="M15 5 L8 12 L15 19" ${a}/>`,
    marker: `<path d="M6 18 L9 9 L15 9 L18 18 Z M10 9 V4 H14 V9" ${a}/>`,
  }[name];
  return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" style="flex:none;display:block">${p}</svg>`;
}

const statusBar = (t) => `<div class="sb"><span>9:41</span><i class="island"></i><span class="sbr"><svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="${t.ink}"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="${t.ink}"/><rect x="10" y="3" width="3" height="9" rx="1" fill="${t.ink}"/><rect x="15" y="0" width="3" height="12" rx="1" fill="${t.ink}"/></svg><svg width="16" height="12" viewBox="0 0 16 12"><path d="M8 11.5 L5.6 8.9 A3.6 3.6 0 0 1 10.4 8.9 Z M2.6 5.9 A7.8 7.8 0 0 1 13.4 5.9 L12 7.4 A5.8 5.8 0 0 0 4 7.4 Z M0 3.1 A11.6 11.6 0 0 1 16 3.1 L14.6 4.6 A9.6 9.6 0 0 0 1.4 4.6Z" fill="${t.ink}"/></svg><svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.5" fill="none" stroke="${t.ink}" opacity=".4"/><rect x="2" y="2" width="20" height="9" rx="2" fill="${t.ink}"/><rect x="24.5" y="4.5" width="1.8" height="4" rx=".9" fill="${t.ink}" opacity=".4"/></svg></span></div>`;

function tabBar(d, t, active) {
  const items = [['write', 'Write'], ['speak', 'Speak'], ['listen', 'Listen']];
  return `<div class="tabbar">${items.map(([k, l]) => {
    const on = k === active;
    const c = on ? (d.key === 'B' ? t.pen : t.ink) : t.muted;
    return `<div class="tab ${on ? 'on' : ''}">${icon(k, d.icon, c, 24)}<span style="color:${c}">${l}</span></div>`;
  }).join('')}</div>`;
}

// The dictionary marker in each direction's style.
function marker(d, t, text) {
  if (d.markerStyle === 'stamp') return `<span class="mk stamp">${text}</span>`;
  if (d.markerStyle === 'swipe') return `<span class="mk swipe">${text}</span>`;
  return `<span class="mk tabm">${text}</span>`;
}

function paperBg(d, t) {
  if (d.paper === 'grid') return `background-color:${t.page};background-image:linear-gradient(${t.ruling} 1px,transparent 1px),linear-gradient(90deg,${t.ruling} 1px,transparent 1px);background-size:14px 14px;background-position:-1px -1px;`;
  if (d.paper === 'seyes') return `background-color:${t.page};background-image:linear-gradient(${t.ruling} 1px,transparent 1px);background-size:100% 8px;`;
  return `background:${t.page};`;
}

function css(d, t, dark) {
  const r = d.radius;
  const btnEdge = d.buttonEdge ? `box-shadow: inset 0 0 0 2px ${t.ink === '#F2F2F2' ? '#121212' : t.ink};` : '';
  return `
  @font-face{font-family:'SysText';src:url(file:///System/Library/Fonts/SFNS.ttf);font-weight:1 1000}
  *{box-sizing:border-box;margin:0;padding:0}
  html,body{width:390px;height:844px;overflow:hidden;background:${t.desk};color:${t.ink};font-family:SysText;-webkit-font-smoothing:antialiased}
  .disp{font-family:'${d.font.family}';font-variation-settings:${d.font.settings};font-weight:${d.font.wDisplay};letter-spacing:-.01em}
  .sb{height:54px;display:flex;align-items:center;justify-content:space-between;padding:0 30px 0 50px;font:600 17px SysText;position:relative}
  .island{position:absolute;left:50%;top:11px;width:124px;height:36px;border-radius:20px;background:#000;transform:translateX(-50%)}
  .sbr{display:flex;gap:6px;align-items:center}
  .hdr{display:flex;align-items:center;justify-content:space-between;padding:6px 20px 8px}
  .wm{font-size:22px}
  .status{display:flex;gap:5px;align-items:center;font:600 13px SysText;color:${t.ink}}
  .wrap{padding:0 16px}
  .page{background:${t.page};border-radius:${r}px;padding:16px 18px;position:relative}
  .page.margin{${paperBg(d, t)}padding-left:${d.key === 'B' ? 40 : 36}px}
  .page.margin:before{content:'';position:absolute;left:${d.key === 'B' ? 26 : 22}px;top:0;bottom:0;width:${d.key === 'C' ? 3 : 1.5}px;background:${t.pen};opacity:${d.key === 'C' ? .9 : .85};${d.key === 'C' ? 'border-radius:2px;top:12px;bottom:12px' : ''}}
  .kick{font:700 11px SysText;letter-spacing:.08em;text-transform:uppercase;color:${t.muted}}
  .muted{color:${t.muted}}
  .strike{text-decoration:line-through;text-decoration-color:${t.pen};text-decoration-thickness:${d.key === 'C' ? 3 : 2.5}px;color:${t.ink}}
  .fix{color:${t.pen}}
  .chip{display:inline-flex;gap:6px;align-items:center;height:32px;padding:0 12px;border-radius:${d.key === 'A' ? 4 : 999}px;border:${d.key === 'C' ? 2 : 1}px solid ${t.ink}${d.key === 'C' ? '' : '99'};font:600 15px SysText;color:${t.ink}}
  .btn{height:52px;border-radius:${d.key === 'A' ? 6 : 999}px;display:flex;align-items:center;justify-content:center;font:600 17px SysText;background:${t.action};color:${t.onAction};${btnEdge}}
  .btn .disp{font-weight:${d.font.wTitle};font-size:18px}
  .tabbar{position:absolute;left:50%;bottom:26px;transform:translateX(-50%);display:flex;gap:4px;padding:6px;border-radius:${d.key === 'A' ? 10 : 999}px;background:${dark ? '#2C2C2C' : '#FFFFFF'};box-shadow:0 6px 24px rgba(0,0,0,${dark ? .5 : .12}),0 0 0 1px ${t.ruling}}
  .tab{width:78px;height:52px;border-radius:${d.key === 'A' ? 6 : 999}px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;font:600 11px SysText}
  .tab.on{background:${dark ? '#3A3A3A' : t.desk}}
  .mk{font-family:'${d.font.family}';font-variation-settings:${d.font.settings};font-weight:${d.font.wDisplay};font-size:21px;color:${t.onMarker};display:inline-block}
  .stamp{background:${t.marker};padding:1px 8px;border-radius:2px;box-shadow:0 0 0 2px ${t.page},0 0 0 3.5px ${t.marker}}
  .swipe{background:${t.marker};padding:0 5px;margin-left:-5px;border-radius:2px 8px 2px 8px}
  .tabm{background:${t.marker};padding:2px 10px;border-radius:8px}
  .row{display:flex;justify-content:space-between;align-items:flex-start;gap:12px;padding:12px 0;border-top:1px solid ${t.ruling}}
  .row:first-child{border-top:0}
  .num{font-family:'${d.font.family}';font-variation-settings:${d.font.settings};font-weight:${d.font.wTitle};font-size:20px}
  .dots{display:flex;gap:6px}.dots i{width:7px;height:7px;border-radius:4px;background:${t.muted};opacity:.35}.dots i.on{width:22px;background:${t.ink};opacity:1}
  `;
}

function writeScreen(d, t, dark) {
  const M0 = mascots[d.key]; const M = (m, t, dark) => dark ? `<div style="width:100%;height:100%;filter:drop-shadow(1.4px 0 0 #F2F2F2) drop-shadow(-1.4px 0 0 #F2F2F2) drop-shadow(0 1.4px 0 #F2F2F2) drop-shadow(0 -1.4px 0 #F2F2F2)">${M0(m, t, dark)}</div>` : M0(m, t, dark);
  return `${statusBar(t)}
  <div class="hdr"><div class="disp wm">Carnet</div><div class="status">${icon('offline', d.icon, t.ink, 16)}Ready offline</div></div>
  <div style="display:flex;gap:10px;padding:4px 20px 12px;align-items:flex-start">
    <div style="flex:1">
      <div class="disp" style="font-size:31px;font-weight:${d.font.wTitle};line-height:1.05">1 thing to fix</div>
      <div style="display:flex;gap:6px;margin-top:10px;font:500 13px/1.35 SysText;color:${t.ink}">${icon('phone', d.icon, t.ink, 16)}<span>Fixed on this iPhone by Apple's on-device model, checked against a French dictionary</span></div>
    </div>
    <div style="width:78px;height:90px;flex:none">${M('spotted', t, dark)}</div>
  </div>
  <div class="wrap" style="display:flex;flex-direction:column;gap:10px">
    <div class="page margin">
      <div class="disp" style="font-size:21px;line-height:1.3;font-weight:${d.font.wDisplay - 50}">Ce matin, j'ai pris <span class="strike">la</span> <span class="fix">le</span> bus pour aller à la salle de sport.</div>
      <div style="height:1px;background:${t.ruling};margin:12px 0 10px"></div>
      <div class="kick">Corrected</div>
      <div style="font:400 15px/1.35 SysText;margin-top:3px">Ce matin, j'ai pris le bus pour aller à la salle de sport.</div>
    </div>
    <div class="page">
      <div class="disp" style="font-size:21px">bus is masculine</div>
      <div style="display:flex;gap:4px;align-items:center;font:400 13px SysText;color:${t.muted};margin-top:4px">${icon('check', d.icon, t.muted, 14)}Matches the French dictionary</div>
      <div style="display:flex;gap:8px;margin-top:12px"><span class="chip">${icon('why', d.icon, t.ink, 16)}Why?</span><span class="chip">Challenge</span></div>
    </div>
    <div class="page" style="${d.markerStyle === 'tab' ? `box-shadow:inset 6px 0 0 ${t.marker}` : ''}">
      <div class="disp" style="font-size:19px;font-weight:${d.font.wTitle}">Your words were right</div>
      <div style="font:500 16px SysText;margin:7px 0 9px">la salle <span class="muted" style="text-decoration:line-through">le salle</span></div>
      ${marker(d, t, 'salle is feminine')}
      <div style="display:flex;gap:5px;align-items:center;font:400 13px SysText;margin-top:${d.markerStyle === 'stamp' ? 9 : 6}px">${icon('marker', d.icon, t.ink, 15)}The model said masculine.</div>
    </div>
  </div>
  ${tabBar(d, t, 'write')}`;
}

function welcomeScreen(d, t, dark) {
  const M0 = mascots[d.key]; const M = (m, t, dark) => dark ? `<div style="width:100%;height:100%;filter:drop-shadow(1.4px 0 0 #F2F2F2) drop-shadow(-1.4px 0 0 #F2F2F2) drop-shadow(0 1.4px 0 #F2F2F2) drop-shadow(0 -1.4px 0 #F2F2F2)">${M0(m, t, dark)}</div>` : M0(m, t, dark);
  return `${statusBar(t)}
  <div class="hdr" style="padding-top:8px"><div class="disp wm">Carnet</div><div class="dots"><i class="on"></i><i></i><i></i><i></i></div><div style="font:600 15px SysText">Skip</div></div>
  <div style="padding:14px 20px 0">
    <div class="disp" style="font-size:36px;line-height:1.04;font-weight:${d.font.wTitle}">French practice for your exam</div>
    <div style="font:400 17px/1.4 SysText;color:${t.muted};margin-top:12px">A French dictionary checks each gender and verb rule before you see it.</div>
  </div>
  <div style="padding:86px 20px 0;position:relative">
    <div style="position:absolute;right:30px;top:6px;width:92px;height:104px;z-index:2">${M('spotted', t, dark)}</div>
    <div class="page margin" style="padding-top:20px;padding-bottom:20px">
      <div class="disp" style="font-size:27px;font-weight:${d.font.wTitle}">Je prends <span class="strike">la</span> <span class="fix">le</span> bus.</div>
      <div style="font:400 15px SysText;color:${t.muted};margin-top:6px">I take the bus.</div>
      <div style="height:1px;background:${t.ruling};margin:14px 0 12px"></div>
      <div class="disp" style="font-size:21px">bus is masculine</div>
      <div style="display:flex;gap:4px;align-items:center;font:400 13px SysText;color:${t.muted};margin-top:4px">${icon('check', d.icon, t.muted, 14)}Matches the French dictionary</div>
    </div>
  </div>
  <div style="position:absolute;left:20px;right:20px;bottom:40px"><div class="btn"><span class="disp">Next</span></div></div>`;
}

function recordScreen(d, t, dark) {
  const M0 = mascots[d.key]; const M = (m, t, dark) => dark ? `<div style="width:100%;height:100%;filter:drop-shadow(1.4px 0 0 #F2F2F2) drop-shadow(-1.4px 0 0 #F2F2F2) drop-shadow(0 1.4px 0 #F2F2F2) drop-shadow(0 -1.4px 0 #F2F2F2)">${M0(m, t, dark)}</div>` : M0(m, t, dark);
  const rows = [
    ['Checks run', '48'],
    ['Ran on this iPhone', '96%', '46 on this iPhone, 2 in the cloud'],
    ['Grammar facts the dictionary confirmed', '70', "61 the model stated, 9 looked up for a fix it didn't explain"],
    ['Facts the model got wrong, fixed by the dictionary', '4'],
    ['Changes turned down, your words kept', '2'],
  ];
  const six = d.markerStyle === 'stamp' ? `<span class="num" style="font-size:96px;line-height:.9;color:${t.onMarker};background:${t.marker};padding:6px 18px 2px;border-radius:4px;display:inline-block;box-shadow:0 0 0 3px ${t.desk},0 0 0 5px ${t.marker}">6</span>`
    : d.markerStyle === 'swipe' ? `<span class="num" style="font-size:100px;line-height:.95;color:${t.onMarker};background:${t.marker};padding:0 14px;border-radius:4px 22px 4px 22px;display:inline-block">6</span>`
    : `<span class="num" style="font-size:96px;line-height:1;color:${t.onMarker};background:${t.marker};padding:4px 22px;border-radius:22px;display:inline-block">6</span>`;
  return `${statusBar(t)}
  <div class="hdr" style="padding:4px 16px 8px"><div style="width:40px;height:40px;border-radius:${d.key === 'A' ? 6 : 20}px;background:${t.page};display:flex;align-items:center;justify-content:center">${icon('back', d.icon, t.ink, 20)}</div><div class="disp" style="font-size:17px;font-weight:${d.font.wTitle}">Dictionary record</div><div style="width:40px"></div></div>
  <div style="padding:10px 20px 0;position:relative">
    <div class="kick">On this iPhone</div>
    <div style="display:flex;align-items:flex-end;justify-content:space-between;margin-top:12px">${six}<div style="width:84px;height:96px">${M('highlighting', t, dark)}</div></div>
    <div class="disp" style="font-size:25px;line-height:1.1;margin-top:14px;font-weight:${d.font.wTitle}">times the dictionary overruled the model</div>
    <div style="font:400 15px/1.4 SysText;color:${t.muted};margin-top:8px">In 48 checks. Every grammar fact the model states is looked up in a French dictionary before you see it.</div>
  </div>
  <div class="wrap" style="margin-top:16px"><div class="page" style="padding-top:4px;padding-bottom:4px">${rows.map(([l, n, s]) => `<div class="row"><div><div style="font:500 15px/1.3 SysText">${l}</div>${s ? `<div style="font:400 12px/1.3 SysText;color:${t.muted};margin-top:2px">${s}</div>` : ''}</div><div class="num">${n}</div></div>`).join('')}</div></div>
  ${tabBar(d, t, 'write')}`;
}

function appIcon(d) {
  const t = d.light;
  const M0 = mascots[d.key]; const M = (m, t, dark) => dark ? `<div style="width:100%;height:100%;filter:drop-shadow(1.4px 0 0 #F2F2F2) drop-shadow(-1.4px 0 0 #F2F2F2) drop-shadow(0 1.4px 0 #F2F2F2) drop-shadow(0 -1.4px 0 #F2F2F2)">${M0(m, t, dark)}</div>` : M0(m, t, dark);
  const bg = d.key === 'B' ? t.marker : t.action;
  return `<div style="width:120px;height:120px;border-radius:27px;background:${bg};display:flex;align-items:center;justify-content:center;overflow:hidden;box-shadow:0 0 0 1px rgba(0,0,0,.08)"><div style="width:84px;height:94px;margin-top:8px">${M('happy', t, false)}</div></div>`;
}

const fontLink = (d) => `<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin><link href="https://fonts.googleapis.com/css2?family=${d.font.css}&display=block" rel="stylesheet">`;

const screens = { write: writeScreen, welcome: welcomeScreen, record: recordScreen };
const b = await chromium.launch();
for (const [key, d0] of Object.entries(directions)) {
  if (only && only !== key) continue;
  const d = { ...d0, key };
  const shots = [];
  for (const mode of ['light', 'dark']) {
    const t = d[mode];
    for (const [sname, fn] of Object.entries(screens)) {
      const html = `<!doctype html><html><head><meta charset="utf-8">${fontLink(d)}<style>${css(d, t, mode === 'dark')}</style></head><body>${fn(d, t, mode === 'dark')}</body></html>`;
      const f = `${OUT}/${key}-${sname}-${mode}.html`;
      fs.writeFileSync(f, html);
      const p = await b.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 3 });
      await p.goto('file://' + f, { waitUntil: 'networkidle' });
      await p.evaluate(() => document.fonts.ready);
      await p.waitForTimeout(300);
      const png = `${OUT}/${key}-${sname}-${mode}.png`;
      await p.screenshot({ path: png });
      await p.close();
      shots.push([sname, mode, png]);
    }
  }
  // Board: palette, type, assets, then 3 light and 3 dark phones.
  const sw = (n, c, on) => `<div style="display:flex;align-items:center;gap:8px;font:500 13px SysText"><i style="width:28px;height:28px;border-radius:6px;background:${c};box-shadow:inset 0 0 0 1px rgba(0,0,0,.15)"></i><span><b>${n}</b> ${c}</span></div>`;
  const L = d.light, D = d.dark;
  const label = { write: 'Write result', welcome: 'Onboarding welcome', record: 'Dictionary record' };
  const phones = (mode) => shots.filter(s => s[1] === mode).map(([s, m, png]) => `<figure style="margin:0"><img src="file://${png}" style="width:390px;height:844px;border-radius:44px;display:block;box-shadow:0 0 0 10px #111,0 10px 40px rgba(0,0,0,.25)"><figcaption style="font:600 15px SysText;margin-top:22px;color:#333">${label[s]}, ${m}</figcaption></figure>`).join('');
  const board = `<!doctype html><html><head><meta charset="utf-8">${fontLink(d)}</head><body style="margin:0;background:#F4F4F4;width:1460px;font-family:SysText"><style>@font-face{font-family:'SysText';src:url(file:///System/Library/Fonts/SFNS.ttf);font-weight:1 1000}</style>
  <div style="padding:48px 60px 20px;display:flex;gap:48px;align-items:flex-start">
    <div style="flex:1">
      <div style="font:700 14px SysText;letter-spacing:.1em;text-transform:uppercase;color:#666">Direction ${key}</div>
      <div style="font-family:'${d.font.family}';font-variation-settings:${d.font.settings};font-weight:${d.font.wTitle};font-size:64px;line-height:1;margin-top:8px;color:#111">${d.name}</div>
      <div style="font:400 20px/1.4 SysText;color:#444;margin-top:10px;max-width:620px">${d.story}.</div>
      <div style="font:400 15px SysText;color:#555;margin-top:14px">Display: ${d.font.family}. Running text: the iOS system face.</div>
    </div>
    <div style="display:grid;grid-template-columns:repeat(2,230px);gap:8px 18px">
      <div style="font:700 12px SysText;color:#666;letter-spacing:.08em">LIGHT</div><div style="font:700 12px SysText;color:#666;letter-spacing:.08em">DARK</div>
      ${sw('desk', L.desk)}${sw('desk', D.desk)}${sw('page', L.page)}${sw('page', D.page)}${sw('ink', L.ink)}${sw('ink', D.ink)}
      ${sw('correction', L.pen)}${sw('correction', D.pen)}${sw('button', L.action)}${sw('button', D.action)}${sw('dictionary', L.marker)}${sw('dictionary', D.marker)}
    </div>
    <div style="text-align:center">${appIcon(d)}<div style="font:500 13px SysText;color:#555;margin-top:8px">App icon draft</div></div>
  </div>
  <div style="display:flex;gap:56px;padding:30px 70px 24px">${phones('light')}</div>
  <div style="display:flex;gap:56px;padding:20px 70px 60px">${phones('dark')}</div>
  </body></html>`;
  const bf = `${OUT}/board-${key}.html`;
  fs.writeFileSync(bf, board);
  const p = await b.newPage({ viewport: { width: 1460, height: 1000 }, deviceScaleFactor: 2 });
  await p.goto('file://' + bf, { waitUntil: 'networkidle' });
  await p.evaluate(() => document.fonts.ready);
  await p.waitForTimeout(400);
  await p.screenshot({ path: `${OUT}/carnet-revamp-direction-${key}.png`, fullPage: true });
  await p.close();
  console.log('done', key);
}
await b.close();
