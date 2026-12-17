// ── Publicación de la app (Vercel ejecuta «node build.js», ver vercel.json) ─────────────────
// La app está escrita en JSX dentro de index.html (<script type="text/babel">). Antes, cada móvil
// o tablet la traducía a JavaScript al abrirla, con Babel dentro del navegador: era casi todo el
// tiempo de carga. Ahora se traduce UNA vez al publicar y la app llega ya lista (y sin descargar
// Babel). Se usan la misma versión de Babel y las mismas opciones que usaba el navegador, así que
// la app funciona exactamente igual.
// index.html no cambia: se sigue editando igual y, abierto tal cual, se traduce en el navegador.
// Uso: node build.js → carpeta dist/ (lo que se publica).
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const Babel = require("@babel/standalone");

const ROOT = __dirname, OUT = path.join(ROOT, "dist");
// No se publican las herramientas de la publicación ni las carpetas internas (las que empiezan por «.»).
const SKIP = new Set(["node_modules", "dist", "build.js", "package.json", "package-lock.json", "vercel.json", "index.html"]);
// Las opciones de Babel en el navegador para <script type="text/babel"> (salvo el mapa de depuración,
// que solo sirve para depurar), sin comentarios para que pese menos.
const OPTS = {
  presets: ["react", "env"],
  plugins: ["transform-class-properties", "transform-object-rest-spread", "transform-flow-strip-types"],
  babelrc: false, configFile: false, comments: false,
};

const t0 = Date.now();
const html = fs.readFileSync(path.join(ROOT, "index.html"), "utf8");
let n = 0;
let out = html.replace(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi, (tag, attrs, src) => {
  if (!/\btype\s*=\s*["']text\/(babel|jsx)["']/i.test(attrs)) return tag; // los demás <script>, tal cual
  if (/\b(src|data-presets|data-plugins|data-type)\s*=/i.test(attrs)) throw new Error("build.js: <script type=\"text/babel\"> con src o data-presets/plugins: no está previsto, revisa build.js");
  n++;
  const t = Date.now();
  const code = Babel.transform(src, { ...OPTS, filename: `app${n}.jsx` }).code;
  new vm.Script(code, { filename: `app${n}.js` }); // si no queda JavaScript válido, no se publica
  console.log(`· código ${n}: ${(src.length / 1e6).toFixed(2)} → ${(code.length / 1e6).toFixed(2)} millones de caracteres en ${((Date.now() - t) / 1000).toFixed(1)} s`);
  const rest = attrs.replace(/\s*\btype\s*=\s*["']text\/(babel|jsx)["']/i, "");
  return `<script${rest}>\n${code.replace(/<\/script/gi, "<\\/script")}\n</script>`;
});
if (!n) throw new Error("build.js: no se encontró el código de la app (<script type=\"text/babel\">) en index.html");
// Ya no hace falta descargar Babel en el móvil.
out = out.replace(/[ \t]*<script\b[^>]*\bsrc\s*=\s*["'][^"']*\/babel(?:\.min)?\.js["'][^>]*><\/script>[ \t]*\r?\n?/gi, "");
if (/<script\b[^>]*text\/babel/i.test(out) || /\/babel(?:\.min)?\.js["']/i.test(out)) throw new Error("build.js: index.html publicado aún traduce en el navegador");
out = out.replace(/<head>/i, "<head>\n<!-- Versión publicada: el código ya viene traducido (build.js). Los cambios se hacen en index.html. -->");

fs.rmSync(OUT, { recursive: true, force: true });
fs.mkdirSync(OUT);
for (const e of fs.readdirSync(ROOT)) {
  if (e.startsWith(".") || SKIP.has(e)) continue;
  fs.cpSync(path.join(ROOT, e), path.join(OUT, e), { recursive: true });
}
fs.writeFileSync(path.join(OUT, "index.html"), out);
console.log(`✓ dist/ lista en ${((Date.now() - t0) / 1000).toFixed(1)} s · index.html ${(html.length / 1e6).toFixed(2)} → ${(out.length / 1e6).toFixed(2)} MB · ${fs.readdirSync(OUT).length} archivos y carpetas`);
