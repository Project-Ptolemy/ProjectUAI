// Draw the client's own icons as 64x64 white PNGs into assets/icons.
//
// Same grid and stroke as the Lucide icons beside them (24 units, 2-unit round
// stroke), but kept here as source, so adding one needs no network.
//
// Usage: node tools/draw_icons.js [name...] && luajit tools/pack_icons.lua
// With names, only those are redrawn.
// Needs `sharp`; set SHARP_MODULE when it is not resolvable from here.
const fs = require('fs');
const path = require('path');
const sharp = require(process.env.SHARP_MODULE || 'sharp');

const p = (...paths) => paths.map((d) => `<path d="${d}"/>`).join('');
const dot = (x, y, r = 1.1) => `<circle cx="${x}" cy="${y}" r="${r}" fill="#fff" stroke="none"/>`;
const circle = (x, y, r) => `<circle cx="${x}" cy="${y}" r="${r}"/>`;
const rect = (x, y, w, h, r) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}"/>`;
const spin = (body, turns) => Array.from({ length: turns }, (_, i) =>
  `<g transform="rotate(${(360 / turns) * i} 12 12)">${body}</g>`).join('');

const ICONS = {
  message: p('M21 12a8 8 0 0 1-11.6 7.1L4 20.5l1.4-4.9A8 8 0 1 1 21 12z'),
  monitor: rect(2, 3, 20, 14, 2) + p('M8 21h8', 'M12 17v4'),
  plug: p('M12 22v-5', 'M9 8V2', 'M15 8V2', 'M18 8v5a4 4 0 0 1-4 4h-4a4 4 0 0 1-4-4V8z'),
  wrench: p('M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94z'),
  bot: rect(4, 8, 16, 12, 2) + p('M12 8V4H8', 'M2 14h2', 'M20 14h2', 'M15 13v2', 'M9 13v2'),
  palette: p('M12 2a10 10 0 0 0 0 20 1.7 1.7 0 0 0 1.7-1.7c0-.45-.2-.85-.45-1.15a1.7 1.7 0 0 1 1.25-2.8h2A5.5 5.5 0 0 0 22 10.85C22 6 17.5 2 12 2z')
    + dot(13.5, 6.5) + dot(17.5, 10.5) + dot(8.5, 7.5) + dot(6.5, 12.5),
  target: circle(12, 12, 10) + circle(12, 12, 6) + circle(12, 12, 2),
  heart: p('M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7z'),
  gift: rect(3, 8, 18, 4, 1) + p('M12 8v13', 'M19 12v7a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-7',
    'M7.5 8a2.5 2.5 0 0 1 0-5C11 3 12 8 12 8s1-5 4.5-5a2.5 2.5 0 0 1 0 5'),
  keyboard: rect(2, 5, 20, 14, 2) + p('M7 15.5h10') + [6.5, 10.2, 13.8, 17.5].map((x) => dot(x, 10)).join(''),
  command: p('M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3'),
  graduation: p('M22 9 12 4 2 9l10 5z', 'M6 11.2V16c0 1.5 2.7 3 6 3s6-1.5 6-3v-4.8', 'M22 9v6'),
  info: circle(12, 12, 10) + p('M12 16.5V12') + dot(12, 8, 1.2),
  shield: p('M20 13c0 5-3.5 7.5-8 9-4.5-1.5-8-4-8-9V6l8-3 8 3z', 'm9 12 2 2 4-4'),
  eye: p('M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7-10-7-10-7z') + circle(12, 12, 3),
  chart: p('M5 20v-7', 'M12 20V4', 'M19 20V9'),
  pencil: p('M17 3a2.83 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5z', 'm15 5 4 4'),
  download: p('M12 3v12', 'm7 10 5 5 5-5', 'M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4'),
  refresh: p('M21 12a9 9 0 0 1-15.5 6.2L3 16', 'M3 21v-5h5', 'M3 12a9 9 0 0 1 15.5-6.2L21 8', 'M21 3v5h-5'),
  newline: p('m9 10-5 5 5 5', 'M20 4v7a4 4 0 0 1-4 4H4'),
  list: p('M9 6h12', 'M9 12h12', 'M9 18h12') + dot(4, 6, 1.3) + dot(4, 12, 1.3) + dot(4, 18, 1.3),
  windowRestore: p('M4 14h6v6', 'M20 10h-6V4', 'M14 10l7-7', 'M3 21l7-7'),
  pin: p('M12 17v5', 'M9 10.8a2 2 0 0 1-1.1 1.8l-1.8.9A2 2 0 0 0 5 15.3V17h14v-1.7a2 2 0 0 0-1.1-1.8l-1.8-.9a2 2 0 0 1-1.1-1.8V3H9z', 'M7 3h10'),
  star: p('m12 2.5 2.9 6 6.6.9-4.8 4.6 1.2 6.5-5.9-3.1-5.9 3.1 1.2-6.5-4.8-4.6 6.6-.9z'),
  infinity: p('M12 12c-2-2.7-4-4-6-4a4 4 0 1 0 0 8c2 0 4-1.3 6-4zm0 0c2 2.7 4 4 6 4a4 4 0 1 0 0-8c-2 0-4 1.3-6 4z'),
  play: p('M7 4.2v15.6L20 12z'),
  store: p('M6 2.5 3.5 6v13.5a2 2 0 0 0 2 2h13a2 2 0 0 0 2-2V6L18 2.5z', 'M3.5 6.5h17', 'M16 10.5a4 4 0 0 1-8 0'),
  puzzle: p('M10 5.5a2 2 0 1 1 4 0V7h3.5a1.5 1.5 0 0 1 1.5 1.5V12h-1.2a2.2 2.2 0 1 0 0 4.4H19v3.1a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 5 19.5v-11A1.5 1.5 0 0 1 6.5 7H10z'),
  calendar: rect(3, 4, 18, 18, 2) + p('M8 2v4', 'M16 2v4', 'M3 10h18'),
  user: circle(12, 7.5, 4) + p('M4.5 21a7.5 7.5 0 0 1 15 0'),
  // The seasons.
  snowflake: spin(p('M12 12V2', 'm9.4 4.2 2.6 2.6 2.6-2.6'), 6),
  ghost: p('M12 2a8 8 0 0 0-8 8v12l3-3 2.5 2.5L12 19l2.5 2.5L17 19l3 3V10a8 8 0 0 0-8-8z') + dot(9, 10, 1.3) + dot(15, 10, 1.3),
  leaf: p('M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10z', 'M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12'),
  feather: p('M20.24 12.24a6 6 0 0 0-8.49-8.49L5 10.5V19h8.5z', 'M16 8 2 22', 'M17.5 15H9'),
  burst: spin(p('M12 7V2.5'), 8) + dot(12, 12, 1.6),
  rainbow: p('M22 18a10 10 0 0 0-20 0', 'M18 18a6 6 0 0 0-12 0', 'M14 18a2 2 0 0 0-4 0'),
  pumpkin: p('M12 7c-5-2-9.2 1-9.2 6.6S7 22 12 20.6c5 1.4 9.2-1.4 9.2-7S17 5 12 7z', 'M12 7c0-2 .8-3.6 2.6-4.6', 'M7.8 15.6c2.6 2 5.8 2 8.4 0') + dot(9, 12, 1.3) + dot(15, 12, 1.3),
  bat: p('M12 8.5c-.7-1-1.3-1.5-2-3l-.5 3C7 7 4 7 1.5 8.5c2 1.3 2.6 3 2.8 5 1.5-.9 2.9-.8 4 .6 1.4-.6 2.9.3 3.7 2.9.8-2.6 2.3-3.5 3.7-2.9 1.1-1.4 2.5-1.5 4-.6.2-2 .8-3.7 2.8-5C20 7 17 7 14.5 8.5l-.5-3c-.7 1.5-1.3 2-2 3z'),
  bell: p('M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9', 'M10.3 21a1.94 1.94 0 0 0 3.4 0'),
  lantern: p('M12 2v2.5', 'M8 4.5h8', 'M8 17.5h8', 'M8 4.5c-7 2.6-7 10.4 0 13', 'M16 4.5c7 2.6 7 10.4 0 13', 'M12 4.5c-3.4 3.4-3.4 9.6 0 13', 'M12 4.5c3.4 3.4 3.4 9.6 0 13', 'M12 17.5V22'),
  clover: spin(p('M12 12c-1.6-1.8-4.4-3.2-4.4-6A2.6 2.6 0 0 1 12 4.2 2.6 2.6 0 0 1 16.4 6c0 2.8-2.8 4.2-4.4 6z'), 3) + p('M12 12c0 4 .6 7 2.4 9.6'),
  egg: p('M12 2.5c4 0 7.5 6 7.5 11a7.5 7.5 0 0 1-15 0c0-5 3.5-11 7.5-11z', 'm5 12.4 2.8 2.4 2.8-2.4 2.8 2.4 2.8-2.4 2.9 2.4'),
  lamp: p('M12 2.5c2.5 3 3 4.6 3 6a3 3 0 0 1-6 0c0-1.4.5-3 3-6z', 'M2.5 14h19c-.8 5-4.6 7.5-9.5 7.5S3.3 19 2.5 14z'),
  blossom: spin(p('M12 9.4c-3-1.4-3.8-5.4-1.6-7.2L12 3.6l1.6-1.4c2.2 1.8 1.4 5.8-1.6 7.2z'), 5) + dot(12, 12, 1.5),
  maple: p('M12 22v-6', 'm12 16-5 1 .8-2.4L3 11.5l2-1L4.2 7l3 .8L8 6l2.4 2.2L9.8 4 12 2l2.2 2-.6 4.2L16 6l.8 1.8 3-.8-.8 3.5 2 1-4.8 3.1.8 2.4z'),
  tree: p('M12 2.5 6 10h3l-4.5 6.5h15L15 10h3z', 'M12 16.5V22'),
};

async function main() {
  const out = path.join(__dirname, '..', 'assets', 'icons');
  const only = process.argv.slice(2);
  for (const name of only) if (!ICONS[name]) throw new Error(`Unknown icon: ${name}`);
  const wanted = Object.entries(ICONS).filter(([name]) => !only.length || only.includes(name));
  for (const [name, body] of wanted) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`;
    // Every pixel is white and only alpha varies, so the client can tint it.
    const { data, info } = await sharp(Buffer.from(svg)).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    for (let i = 0; i < data.length; i += 4) data[i] = data[i + 1] = data[i + 2] = 255;
    fs.writeFileSync(path.join(out, `${name}.png`),
      await sharp(data, { raw: info }).png({ compressionLevel: 9 }).toBuffer());
  }
  console.log(`Drew ${wanted.length} icons.`);
}
main().catch((error) => { console.error(error); process.exit(1); });
