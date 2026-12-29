"""runtime.py [<id><form>…]: builds each plant that run.py made, opens it in a browser with session.js, and prints where the
session differs from the clean project's. Each run writes to a new folder and removes nothing."""
import concurrent.futures, difflib, functools, html, http.server, pathlib, re, subprocess, sys, tempfile, threading
S = pathlib.Path(__file__).resolve().parent.parent
O = pathlib.Path(tempfile.mkdtemp(prefix="rt-", dir=S / "work"))


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *words):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=str(O)))
threading.Thread(target=server.serve_forever, daemon=True).start()


def session(name):
    d = S / "work" / name
    if name.endswith("R"):
        (d / "index.html").write_text((S / "app/index.html").read_text().replace("main.ts", "main.tsx"))
    p = subprocess.run([str(S / "node_modules/.bin/vite"), "build", "--logLevel", "error", "--base", "./", "--outDir", str(O / name)], cwd=d, capture_output=True, text=True, timeout=60)
    if p.returncode:
        return name, ["BUILD FAILED " + (p.stdout + p.stderr).strip()[:200]]
    page = O / name / "index.html"
    page.write_text(page.read_text().replace("<head>", "<head><script>" + (S / "tools/session.js").read_text() + "</script>", 1))
    p = subprocess.run(["/usr/bin/chromium", "--headless", "--disable-gpu", f"--user-data-dir={O}/profile-{name}", "--virtual-time-budget=8000", "--dump-dom", f"http://127.0.0.1:{server.server_port}/{name}/index.html"], capture_output=True, text=True, timeout=60)
    m = re.search(r'<pre id="told">(.*?)</pre>', p.stdout, re.S)
    return name, html.unescape(m[1]).splitlines() if m else ["NO END: " + p.stdout[-300:] + p.stderr[-300:]]


names = sys.argv[1:] or [p.name for p in sorted((S / "work").iterdir()) if re.fullmatch(r"\d+\w*[TSR]", p.name)]
with concurrent.futures.ThreadPoolExecutor(6) as pool:
    got = dict(pool.map(session, ["cleanS", "cleanR", *[n for n in names if not n.startswith("clean")]]))
for c in ("cleanS", "cleanR"):
    print("##", c, *got[c], sep="\n   ")
for n, told in got.items():
    if n.startswith("clean"):
        continue
    clean = got["cleanR" if n.endswith("R") else "cleanS"]
    d = [l for l in difflib.unified_diff(clean, told, n=0, lineterm="") if l[:1] in "+-" and l[:3] not in ("+++", "---")]
    print(f"## {n}: " + ("" if d else "the same as clean"), *d, sep="\n   " if d else "")
