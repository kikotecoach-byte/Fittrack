// ── Publicación de la app (Vercel ejecuta «node build.js», ver vercel.json) ─────────────────
// La app está escrita en JSX dentro de index.html (<script type="text/babel">). Antes, cada móvil
// o tablet la traducía a JavaScript al abrirla, con Babel dentro del navegador: era casi todo el
// tiempo de carga. Ahora se traduce UNA vez al publicar y la app llega ya lista (y sin descargar
// Babel). Se usan la misma versión de Babel y las mismas opciones que usaba el navegador, así que
// la app funciona exactamente igual.
// Además, en la versión publicada:
//   · React, ReactDOM y Supabase se sirven desde la propia web (carpeta vendor/), con la versión
//     exacta de package.json, en vez de desde webs externas (cdnjs, jsdelivr): si una de esas webs
//     cae o la manipulan, la app no se entera, y abre menos conexiones al arrancar.
//   · Las letras (Plus Jakarta Sans y JetBrains Mono) también van en la web (carpeta fonts/): ya no
//     se pide nada a Google al abrir la app (privacidad) y se pinta antes.
//   · Lleva una política de seguridad (CSP) que solo deja ejecutar el código de la propia app.
// index.html no cambia: se sigue editando igual y, abierto tal cual, se traduce en el navegador.
// Uso: node build.js → carpeta dist/ (lo que se publica).
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm"), crypto = require("crypto");
const Babel = require("@babel/standalone");

const ROOT = __dirname, OUT = path.join(ROOT, "dist");
// No se publican las herramientas de la publicación, la documentación (SQL, notas de seguridad),
// el código del servidor ni las carpetas internas (las que empiezan por «.»).
const SKIP = new Set(["node_modules", "dist", "build.js", "package.json", "package-lock.json", "vercel.json",
  "index.html", "docs", "supabase", "README.md"]);
// Las opciones de Babel en el navegador para <script type="text/babel"> (salvo el mapa de depuración,
// que solo sirve para depurar), sin comentarios para que pese menos.
const OPTS = {
  presets: ["react", "env"],
  plugins: ["transform-class-properties", "transform-object-rest-spread", "transform-flow-strip-types"],
  babelrc: false, configFile: false, comments: false,
};
const fail = (msg) => { throw new Error("build.js: " + msg); };
const pkgVersion = (pkg) => JSON.parse(fs.readFileSync(path.join(ROOT, "node_modules", pkg, "package.json"), "utf8")).version;
const sha256 = (s) => crypto.createHash("sha256").update(s, "utf8").digest("base64");

const t0 = Date.now();
// (saltos de línea a «\n», como los deja el navegador al leer la página: así cuadran las huellas de la CSP)
const html = fs.readFileSync(path.join(ROOT, "index.html"), "utf8").replace(/\r\n?/g, "\n");
const files = []; // [ruta en dist, contenido o ruta de origen]

// 1) Traduce el código de la app.
let n = 0;
let out = html.replace(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi, (tag, attrs, src) => {
  if (!/\btype\s*=\s*["']text\/(babel|jsx)["']/i.test(attrs)) return tag; // los demás <script>, tal cual
  if (/\b(src|data-presets|data-plugins|data-type)\s*=/i.test(attrs)) fail("<script type=\"text/babel\"> con src o data-presets/plugins: no está previsto, revisa build.js");
  n++;
  const t = Date.now();
  const code = Babel.transform(src, { ...OPTS, filename: `app${n}.jsx` }).code;
  new vm.Script(code, { filename: `app${n}.js` }); // si no queda JavaScript válido, no se publica
  console.log(`· código ${n}: ${(src.length / 1e6).toFixed(2)} → ${(code.length / 1e6).toFixed(2)} millones de caracteres en ${((Date.now() - t) / 1000).toFixed(1)} s`);
  const rest = attrs.replace(/\s*\btype\s*=\s*["']text\/(babel|jsx)["']/i, "");
  return `<script${rest}>\n${code.replace(/<\/script/gi, "<\\/script")}\n</script>`;
});
if (!n) fail("no se encontró el código de la app (<script type=\"text/babel\">) en index.html");
// Ya no hace falta descargar Babel en el móvil.
out = out.replace(/[ \t]*<script\b[^>]*\bsrc\s*=\s*["'][^"']*\/babel(?:\.min)?\.js["'][^>]*><\/script>[ \t]*\r?\n?/gi, "");
if (/<script\b[^>]*text\/babel/i.test(out) || /\/babel(?:\.min)?\.js["']/i.test(out)) fail("index.html publicado aún traduce en el navegador");

// 2) Librerías desde la propia web (vendor/), con la versión exacta instalada.
const LIBS = [
  { re: /https:\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/react\/([\d.]+)\/umd\/react\.production\.min\.js/, pkg: "react", file: "umd/react.production.min.js", name: "react" },
  { re: /https:\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/react-dom\/([\d.]+)\/umd\/react-dom\.production\.min\.js/, pkg: "react-dom", file: "umd/react-dom.production.min.js", name: "react-dom" },
  { re: /https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js@([\d.]+)/, pkg: "@supabase/supabase-js", file: "dist/umd/supabase.js", name: "supabase-js" },
];
for (const L of LIBS) {
  const tag = new RegExp(`<script\\s+src=["']${L.re.source}["']\\s*><\\/script>`);
  const m = out.match(tag);
  if (!m) fail(`index.html ya no carga ${L.pkg} desde ${L.re.source}: actualiza la lista LIBS de build.js`);
  const want = m[1], have = pkgVersion(L.pkg);
  // index.html pide una versión exacta (React) o solo la principal (supabase-js@2): la instalada debe encajar.
  if (!(have === want || have.startsWith(want + "."))) fail(`index.html pide ${L.pkg}@${want} y package.json tiene ${have}`);
  const name = `vendor/${L.name}-${have}.min.js`;
  files.push([name, path.join(ROOT, "node_modules", L.pkg, L.file)]);
  out = out.replace(tag, `<script src="/${name}"></script>`);
  console.log(`· ${L.pkg} ${have} → /${name}`);
}

// 3) Letras desde la propia web (fonts/), en vez de Google Fonts.
const FONTS = [
  { family: "Plus Jakarta Sans", pkg: "@fontsource-variable/plus-jakarta-sans", base: "plus-jakarta-sans", url: "Plus+Jakarta+Sans", preload: true },
  { family: "JetBrains Mono", pkg: "@fontsource-variable/jetbrains-mono", base: "jetbrains-mono", url: "JetBrains+Mono" },
];
const gf = out.match(/[ \t]*<link\s+href=["']https:\/\/fonts\.googleapis\.com\/css2\?([^"']*)["']\s+rel=["']stylesheet["']\s*>[ \t]*\r?\n?/);
if (!gf) fail("no se encontró el enlace a Google Fonts en index.html: actualiza FONTS en build.js");
const asked = [...gf[1].matchAll(/family=([^:&]+)/g)].map(x => x[1]);
if (asked.join("|") !== FONTS.map(f => f.url).join("|")) fail(`index.html pide las letras ${asked.join(", ")}: actualiza FONTS en build.js`);
let faces = "", preloads = "";
for (const F of FONTS) {
  const v = pkgVersion(F.pkg), css = fs.readFileSync(path.join(ROOT, "node_modules", F.pkg, "wght.css"), "utf8");
  for (const sub of ["latin-ext", "latin"]) { // el orden de Google: primero latin-ext, luego latin
    const id = `${F.base}-${sub}-wght-normal`;
    const blk = css.match(new RegExp(`/\\* ${id} \\*/\\s*@font-face\\s*\\{([^}]*)\\}`));
    if (!blk) fail(`no se encontró ${id} en ${F.pkg}`);
    const weight = (blk[1].match(/font-weight:\s*([^;]+);/) || [])[1], range = (blk[1].match(/unicode-range:\s*([^;]+);/) || [])[1];
    if (!weight || !range) fail(`${id}: faltan font-weight o unicode-range`);
    const name = `fonts/${id}-${v}.woff2`;
    files.push([name, path.join(ROOT, "node_modules", F.pkg, "files", `${id}.woff2`)]);
    faces += `@font-face{font-family:'${F.family}';font-style:normal;font-display:swap;font-weight:${weight};src:url(/${name}) format('woff2');unicode-range:${range};}\n`;
    if (F.preload && sub === "latin") preloads += `<link rel="preload" href="/${name}" as="font" type="font/woff2" crossorigin>\n`;
  }
}
out = out.replace(gf[0], `${preloads}<style>\n${faces}</style>\n`);
out = out.replace(/[ \t]*<link\s+rel=["']preconnect["']\s+href=["']https:\/\/fonts\.gstatic\.com["'][^>]*>[ \t]*\r?\n?/, "");
const left = out.match(/<(?:script|link)\b[^>]*(?:cdnjs\.cloudflare\.com|cdn\.jsdelivr\.net\/npm|fonts\.googleapis\.com|fonts\.gstatic\.com)[^>]*>/i);
if (left) fail(`aún se carga algo de fuera: ${left[0]}`);

// 4) Política de seguridad (CSP): solo se ejecuta el código de la propia app (cada <script> en línea
//    va con su huella sha256) y las librerías de vendor/. Lo demás, lo justo para que todo funcione.
const sbUrl = (html.match(/const SUPABASE_URL\s*=\s*"(https:\/\/[a-z0-9]+\.supabase\.co)"/) || [])[1];
if (!sbUrl) fail("no se encontró SUPABASE_URL en index.html");
const hashes = [];
for (const m of out.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)) {
  if (/\bsrc\s*=/i.test(m[1])) continue;
  hashes.push(`'sha256-${sha256(m[2])}'`);
}
const CSP = [
  "default-src 'self'",
  `script-src 'self' ${hashes.join(" ")}`,
  "style-src 'self' 'unsafe-inline'",
  "font-src 'self' data:",
  "img-src 'self' data: blob: https:",
  "media-src 'self' data: blob: https:",
  `connect-src 'self' ${sbUrl} ${sbUrl.replace("https://", "wss://")}`,
  "frame-src https://www.youtube-nocookie.com https://www.youtube.com",
  "worker-src 'self'",
  "manifest-src 'self'",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
].join("; ");
out = out.replace(/<head>/i, `<head>\n<!-- Versión publicada: el código ya viene traducido (build.js). Los cambios se hacen en index.html. -->\n<meta http-equiv="Content-Security-Policy" content="${CSP}">`);
if (out.indexOf("Content-Security-Policy") > out.search(/<script\b/i)) fail("la política de seguridad tiene que ir antes del primer <script>");
console.log(`· política de seguridad: ${hashes.length} bloques de código propios permitidos`);

// 5) Escribe dist/.
fs.rmSync(OUT, { recursive: true, force: true });
fs.mkdirSync(OUT);
for (const e of fs.readdirSync(ROOT)) {
  if (e.startsWith(".") || SKIP.has(e)) continue;
  fs.cpSync(path.join(ROOT, e), path.join(OUT, e), { recursive: true });
}
for (const [dest, src] of files) {
  fs.mkdirSync(path.dirname(path.join(OUT, dest)), { recursive: true });
  fs.copyFileSync(src, path.join(OUT, dest));
}
fs.writeFileSync(path.join(OUT, "index.html"), out);
console.log(`✓ dist/ lista en ${((Date.now() - t0) / 1000).toFixed(1)} s · index.html ${(html.length / 1e6).toFixed(2)} → ${(out.length / 1e6).toFixed(2)} MB · ${fs.readdirSync(OUT).length} archivos y carpetas`);
