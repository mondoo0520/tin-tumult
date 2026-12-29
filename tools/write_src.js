// Writes scripts exported from Studio (tools/export_scripts.luau) into <repo>/src as .luau files.
// Usage: node tools/write_src.js <repo root> [--clean] <saved export output>...
// --clean removes src/ first. Full (unfiltered) exports only, so files of deleted scripts go away.
const fs = require("fs");
const path = require("path");

const args = process.argv.slice(2);
const clean = args.includes("--clean");
const [repo, ...files] = args.filter((a) => a !== "--clean");
if (!repo || files.length === 0) {
	console.error("usage: node write_src.js <repo root> [--clean] <export file>...");
	process.exit(2);
}
const root = path.resolve(repo, "src");

const HEAD = /^TTEXPORT v2 chunk=(\d+) of=(\d+) scripts=(\d+) pieces=(\d+) bytes=(\d+)/;
const SAFE = /^[A-Za-z0-9_][A-Za-z0-9_.\/-]*\.luau$/;
let meta = null;
let filtered = false;
const chunks = new Set();
const scripts = new Map(); // rel path -> { n, pieces }
let pieceCount = 0;

for (const file of files) {
	const text = fs.readFileSync(file, "utf8");
	const lines = text.split("\n");
	const m = HEAD.exec(lines[0]);
	if (!m) throw new Error("no export header: " + file);
	if (!text.trimEnd().endsWith("TTEND")) throw new Error("output was cut off: " + file);
	const cur = { of: +m[2], scripts: +m[3], pieces: +m[4], bytes: +m[5] };
	if (meta && JSON.stringify(meta) !== JSON.stringify(cur)) throw new Error("files are from different exports: " + file);
	meta = cur;
	if (lines[0].includes("filtered=1")) filtered = true;
	if (chunks.has(+m[1])) throw new Error("chunk given twice: " + m[1]);
	chunks.add(+m[1]);
	for (const line of lines) {
		if (!line.startsWith("{")) continue;
		const rec = JSON.parse(line);
		if (!SAFE.test(rec.p) || rec.p.includes("..") || rec.p.includes("//")) throw new Error("bad path: " + rec.p);
		let s = scripts.get(rec.p);
		if (!s) scripts.set(rec.p, (s = { n: rec.n || 1, pieces: [] }));
		const k = (rec.k || 1) - 1;
		if (s.pieces[k] !== undefined) throw new Error("piece given twice: " + rec.p);
		s.pieces[k] = rec.s;
		pieceCount += 1;
	}
}

if (chunks.size !== meta.of) throw new Error(`chunks ${chunks.size} of ${meta.of}`);
if (pieceCount !== meta.pieces) throw new Error(`pieces ${pieceCount} of ${meta.pieces}`);
if (scripts.size !== meta.scripts) throw new Error(`scripts ${scripts.size} of ${meta.scripts}`);
let bytes = 0;
for (const [rel, s] of scripts) {
	for (let i = 0; i < s.n; i++) if (typeof s.pieces[i] !== "string") throw new Error("missing piece: " + rel);
	s.text = s.pieces.join("");
	bytes += Buffer.byteLength(s.text, "utf8");
}
if (bytes !== meta.bytes) throw new Error(`bytes ${bytes} of ${meta.bytes}`);

if (clean) {
	if (filtered) throw new Error("--clean needs a full export");
	fs.rmSync(root, { recursive: true, force: true });
}
let lineCount = 0;
const tops = {};
for (const [rel, s] of scripts) {
	const target = path.resolve(root, rel);
	if (!target.startsWith(root + path.sep)) throw new Error("bad path: " + rel);
	let text = s.text.replace(/\r\n/g, "\n");
	if (!text.endsWith("\n")) text += "\n";
	lineCount += text.split("\n").length - 1;
	fs.mkdirSync(path.dirname(target), { recursive: true });
	fs.writeFileSync(target, text, "utf8");
	const top = rel.split("/")[0];
	tops[top] = (tops[top] || 0) + 1;
}
console.log(`wrote ${scripts.size} scripts, ${bytes} bytes, ${lineCount} lines -> ${root}`);
console.log(Object.entries(tops).map(([k, v]) => `${k}=${v}`).join(" "));
