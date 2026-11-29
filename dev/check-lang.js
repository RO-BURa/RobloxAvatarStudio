// Lists Korean UI strings in src/*.luau that have no English entry in src/Lang.luau.
// Usage: node dev/check-lang.js
const fs = require('fs');
const path = require('path');
const src = path.join(__dirname, '..', 'src');

const keys = new Set();
for (const line of fs.readFileSync(path.join(src, 'Lang.luau'), 'utf8').split('\n')) {
	const m = line.match(/^\t\["(.*)"\] = "(.*)",$/);
	if (m) keys.add(m[1]);
}
// handled by word-order RULES in Lang.luau, or intentionally bilingual
const ignore = ['(으)로 변환', '(리그 %d개)', '번째', '개 붙였음', '에 입히는 중', '은(는) Accessory', 'Language', '한국어', 'Auto / 자동'];

let missing = 0;
for (const f of fs.readdirSync(src)) {
	if (!f.endsWith('.luau') || f === 'Lang.luau') continue;
	fs.readFileSync(path.join(src, f), 'utf8').split('\n').forEach((ln, i) => {
		if (/^\s*--/.test(ln)) return;
		const re = /"((?:[^"\\]|\\.)*)"/g;
		let m;
		while ((m = re.exec(ln))) {
			const s = m[1];
			if (/[가-힣]/.test(s) && !keys.has(s) && !ignore.some((x) => s.includes(x))) {
				console.log(`${f}:${i + 1}  ${s}`);
				missing++;
			}
		}
	});
}
console.log(missing ? `\n${missing} untranslated: add [Korean, English] pairs to dev/lang/en.json, then run node dev/lang/build.js` : 'all translated');
