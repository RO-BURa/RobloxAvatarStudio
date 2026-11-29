// Dev server: serves src/*.luau as JSON so a Studio-side harness can rebuild
// the plugin's ModuleScripts and mount it into mock dock widgets (no restart).
// Usage: node dev/serve.js   (listens on 127.0.0.1:34874)
const http = require("http");
const fs = require("fs");
const path = require("path");

const SRC = path.join(__dirname, "..", "src");

http
	.createServer((req, res) => {
		if (req.url.startsWith("/mount")) {
			res.end(fs.readFileSync(path.join(__dirname, "mount.luau"), "utf8"));
			return;
		}
		const files = {};
		for (const f of fs.readdirSync(SRC)) {
			if (f.endsWith(".luau")) files[f] = fs.readFileSync(path.join(SRC, f), "utf8");
		}
		res.setHeader("Content-Type", "application/json");
		res.end(JSON.stringify(files));
	})
	.listen(34874, "127.0.0.1", () => console.log("serving " + SRC + " on 127.0.0.1:34874"));
