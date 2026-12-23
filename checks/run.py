"""Drives a separate copy of build/Onward.app through its MCP server on the made-up pages, with its own data folder.
Modes: auto, work (resumes and applications), ask.
Requests that need the person's answer are listed in the second half: press Allow or Don't in Onward."""
PORT = "4198" if "work" in __import__("sys").argv else "4199"  # so two sets can run at once
import functools, json, os, re, signal, subprocess, sys
print = functools.partial(print, flush=True)
signal.alarm(170 if "ask" in sys.argv else 100)
B = "http://127.0.0.1:" + PORT + "/"
import atexit, shutil, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
LIVE = "--live" in sys.argv  # the installed app with the person's own data; otherwise a copy of its own
env, web, app = dict(os.environ), None, None
BIN = os.path.expanduser("~/Applications/Onward.app/Contents/MacOS/") if LIVE else HERE + "/../build/Onward.app/Contents/MacOS/"
if not LIVE:
    HOME = tempfile.mkdtemp(prefix="onw", dir="/tmp"); env["ONWARD_CHECKS"] = HOME
    web = subprocess.Popen([sys.executable, "-m", "http.server", PORT, "--bind", "127.0.0.1", "-d", HERE + "/pages"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    app = subprocess.Popen([BIN + "Onward"], env=env, stderr=subprocess.DEVNULL)
    for _ in range(80):
        if os.path.exists(HOME + "/onward.sock"): break
        time.sleep(.1)
    atexit.register(lambda: (app.terminate(), web.terminate(), app.wait(), shutil.rmtree(HOME, ignore_errors=True)))
p = subprocess.Popen([BIN + "onward-mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
n = 0
def rpc(m, params=None):
    global n; n += 1
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": m, "params": params or {}}) + "\n"); p.stdin.flush()
    return json.loads(p.stdout.readline())
def call(tool, **a):
    r = rpc("tools/call", {"name": tool, "arguments": a})["result"]; c = r["content"][0]
    return (not r.get("isError")), c.get("text", c.get("mimeType"))
bad = 0
def check(name, ok, seen=""):
    global bad; bad += not ok; print("ok  " if ok else "FAIL", name, "" if ok else "| " + str(seen)[:900])
def ref(text, label):
    m = re.search(r'\[(\S+) \S+ "' + re.escape(label), text); return m.group(1) if m else "0"
mode = next((a for a in sys.argv[1:] if not a.startswith("--")), "auto")
check("starts", rpc("initialize", {"protocolVersion": "2025-06-18"})["result"]["serverInfo"]["name"] == "onward")
if mode == "auto":
    check("lists tools", len(rpc("tools/list")["result"]["tools"]) == 28)
    ok, t = call("open_page", url=B + "jobs.html"); check("opens a page", ok, t)
    call("wait_for", text="LATE-TEXT")
    ok, t = call("read_page")
    for w in ["Product Designer", "Bengaluru", "SHADOW-TEXT", "LATE-TEXT", "FRAME-TEXT", "END-OF-PAGE"]: check("read_page has " + w, w in t, t)
    check("read_page leaves hidden text out", "HIDDEN-TEXT" not in t, t)
    for v in ["markdown", "compact", "semantic", "forms"]:
        ok, x = call("extract_page", view=v); print(f"     {v}: {len(x)} characters; has", [w for w in ["Product Designer", "SHADOW-TEXT", "LATE-TEXT", "FRAME-TEXT", "END-OF-PAGE"] if w in x]); check("extract_page " + v, ok and len(x) > 60, x)
    call("click", ref=ref(t, "Shadow button")); check("presses inside a shadow part", "shadow pressed" in call("read_page")[1])
    ok, t = call("type_text", ref=ref(t, "Note"), text="hello"), call("read_page")[1]
    call("click", ref=ref(t, "Show note")); t = call("read_page")[1]; check("types and presses inside a frame", "FRAME-OK hello" in t, t)
    ok, x = call("scroll", direction="bottom"); check("scrolls", ok and " 0 below" in x, x)
    ok, x = call("type_text", ref=ref(t, "Search jobs"), text="designer", press_enter=True); check("searches with Enter", ok and "q=designer" in x, x)
    t = call("read_page")[1]; ok, x = call("click", ref=ref(t, "Product Designer")); check("opens a job", "job.html" in x, x)
    t = call("read_page")[1]
    check("fills a field", call("type_text", ref=ref(t, "Full name"), text="Test Person")[0]); check("chooses", call("choose_option", ref=ref(t, "Notice period"), option="30 days")[0])
    check("ticks", call("click", ref=ref(t, "Open to remote"))[0]); check("writes long text", call("type_text", ref=ref(t, "Why you?"), text="Line one\nLine two")[0])
    ok, x = call("type_text", ref=ref(t, "PAN number"), text="X"); check("refuses an ID number", not ok, x)
    t = call("read_page")[1]; check("page holds it all", all(w in t for w in ['value "Test Person"', 'chosen "30 days"', "remote\" on", "NOT-SENT"]), t)
    check("takes a picture", call("screenshot") == (True, "image/jpeg"))
    call("open_page", url=B + "login.html"); t = call("read_page")[1]; x = "".join(call("extract_page", view=v)[1] for v in ["markdown", "compact", "semantic", "forms"])
    check("password never leaves", "hunter-test-1" not in t + x and "sign-in form" in t, t + x)
    check("refuses the password field", not call("type_text", ref=ref(t, "Password"), text="x")[0]); check("refuses Sign in", not call("click", ref=ref(t, "Sign in"))[0])
    check("refuses file addresses", not call("open_page", url="file:///etc/hosts")[0])
elif mode == "work":
    text = """Test Person
Senior AI Engineer
test@example.com | Pune, India
SKILLS Python, FastAPI, LangGraph
Senior Engineer    Jan '26 — Present
Real Works    Remote
Built RAG search over 200 files with LangGraph.
BE in Electronics, Pune University"""
    open(HOME + "/r.txt", "w").write(text)
    subprocess.run(["/usr/sbin/cupsfilter", "-i", "text/plain", "-m", "application/pdf", HOME + "/r.txt"], stdout=open(HOME + "/Resumes/mine.pdf", "wb"), stderr=subprocess.DEVNULL)
    ok, t = call("read_resume", resume="mine.pdf"); check("reads a resume", ok and "LangGraph" in t, t)
    check("no path tricks", not call("read_resume", resume="../r.txt")[0])
    call("open_page", url=B + "list.html"); ok, t = call("collect_listings", scrolls=6)
    check("collects a growing list", ok and int(t.split()[0]) >= 10 and "Test role 1 | Company 1 |" in t and "page=2" in t and "/jobs |" not in t, t)
    ok, t = call("read_job", url=B + "ai.html", save=True); check("reads a late job", ok and "Company: Made-up Labs" in t and "Pune, IN" in t and "INR 10 – 20 per year" in t and "Saved" in t, t)
    check("leaves menus and other jobs out", "MENU-WORD" not in t and "OTHER-JOB" not in t, t)
    job = B + "ai.html"
    check("shortlists", call("shortlist_job", url=job, fit="strong", why="RAG")[0] and "strong" in call("list_jobs")[1])
    d = {"name": "Test Person", "headline": "Senior AI Engineer", "contact": ["test@example.com"], "summary": "Builds RAG systems with Python.", "skills": [{"name": "AI", "items": ["LangGraph", "Python"]}], "experience": [{"title": "Senior Engineer", "company": "Real Works", "period": "Jan '26 — Present", "bullets": ["Built RAG search over 200 files."]}], "education": ["BE in Electronics, Pune University"]}
    ok, t = call("make_resume", job_url=job, resume="mine.pdf", draft=d); check("makes a resume", ok and "Tailored/" in t, t)
    ok, x = call("read_resume", resume="Tailored/Test Person - Made-up Labs.pdf"); check("the PDF reads back", ok and "Real Works" in x, x)
    worse = json.loads(json.dumps(d)); worse["experience"][0]["bullets"] = ["Cut costs 40% with Kubernetes."]; bad_ok, x = call("make_resume", job_url=job, resume="mine.pdf", draft=worse); check("refuses made-up facts", not bad_ok and "40" in x and "Kubernetes" in x, x)
    call("open_page", url=B + "job.html?id=1"); t = call("read_page")[1]; check("attaches it", "Test Person - Made-up Labs.pdf" in call("attach_resume", ref=ref(t, "Resume"), resume="Tailored/Test Person - Made-up Labs.pdf")[1])
    check("applied needs the person's yes", not call("update_application", job_url=job, status="applied", note="x")[0]); check("records ready", call("update_application", job_url=job, status="ready", note="Filled in.")[0] and "ready" in call("list_applications")[1])
    check("asks no secrets", not call("ask_question", question="What is your PAN number?")[0])
    check("offers prompts", len(rpc("prompts/list")["result"]["prompts"]) == 2)
elif mode == "ask":
    call("open_page", url=B + "job.html?id=1"); t = call("read_page")[1]; call("type_text", ref=ref(t, "Full name"), text="Test Person")
    ok, x = call("click", ref=ref(t, "Submit application")); print(ok, x); print(re.search(r"(NOT-)?SENT.*", call("read_page")[1]))
print("problems:", bad); sys.exit(bad > 0)
