import { chromium } from 'playwright';
import fs from 'node:fs';
import { directions } from './directions.mjs';
import { mascots } from './mascots.mjs';
const out = process.argv[2];
const EDGE = 'filter:drop-shadow(1.6px 0 0 #F2F2F2) drop-shadow(-1.6px 0 0 #F2F2F2) drop-shadow(0 1.6px 0 #F2F2F2) drop-shadow(0 -1.6px 0 #F2F2F2)';
let h = '<body style="margin:0;font:14px sans-serif">';
for (const [k, d] of Object.entries(directions)) for (const mode of ['light', 'dark']) {
  const t = d[mode];
  h += `<div style="display:flex;gap:20px;align-items:end;padding:16px;background:${t.desk}">`;
  for (const m of ['spotted', 'highlighting', 'happy']) for (const sz of [160, 56, 30]) h += `<div style="width:${sz}px;height:${sz * 1.12}px;${mode === 'dark' ? EDGE : ''}">${mascots[k](m, t, mode === 'dark')}</div>`;
  h += '</div>';
}
fs.writeFileSync(out + '.html', h + '</body>');
const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1200, height: 600 } });
await p.goto('file://' + out + '.html'); await p.screenshot({ path: out, fullPage: true }); await b.close();
