import os, json, time, urllib.request
tok = os.environ["GH_TOKEN"]; REPO="skysay110/nnvideo"
def api(p):
    r = urllib.request.Request("https://api.github.com"+p)
    r.add_header("Authorization","Bearer "+tok); r.add_header("Accept","application/vnd.github+json"); r.add_header("User-Agent","p")
    with urllib.request.urlopen(r, timeout=60) as x: return json.loads(x.read().decode())
for i in range(90):
    r0 = api("/repos/%s/actions/runs?per_page=1"%REPO)["workflow_runs"][0]
    print(i, r0["head_sha"][:7], r0["status"], r0["conclusion"], r0["id"], flush=True)
    if r0["head_sha"].startswith("79997d6") and r0["status"]=="completed":
        print("CONC", r0["conclusion"], flush=True)
        if r0["conclusion"]=="success":
            a = api("/repos/%s/actions/runs/%s/artifacts"%(REPO,r0["id"]))["artifacts"][0]
            print("AID", a["id"], flush=True)
        break
    time.sleep(20)









