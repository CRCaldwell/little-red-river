"""The archive push must survive another run or a merge landing first (2026-12-23: a refused push stopped the feed)."""
import io
import os
import re
import subprocess
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "backend" / "push_archive.sh"


def git(cwd, *a):
    return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *a], cwd=cwd, check=True,
                          capture_output=True, text=True).stdout.strip()


def put(repo, path, text):
    f = repo / path
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text)


def commit(repo, path, text):
    put(repo, path, text)
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", path)


def setup(tmp_path):
    """A remote, someone else's full clone, and the collector's shallow clone (like actions/checkout)."""
    remote, other, run = tmp_path / "remote.git", tmp_path / "other", tmp_path / "run"
    git(tmp_path, "init", "-q", "--bare", "-b", "main", str(remote))
    git(tmp_path, "clone", "-q", str(remote), str(other))
    git(other, "checkout", "-qB", "main")
    for d in ("swpa-archive", "reports", "usace-forecast-archive"):
        put(other, f"data/{d}/a.json", "1\n")
    commit(other, "code.txt", "1\n")
    git(other, "branch", "feature")
    commit(other, "code.txt", "2\n")
    git(other, "push", "-q", "origin", "main")
    git(tmp_path, "clone", "-q", "--depth", "1", f"file://{remote}", str(run))
    return remote, other, run


def push(run):
    return subprocess.run(["bash", str(SCRIPT), "main"], cwd=run, capture_output=True, text=True,
                          env={**os.environ, "RETRY_WAIT": "0"})


def test_nothing_new(tmp_path):
    remote, _, run = setup(tmp_path)
    before = git(remote, "rev-parse", "main")
    assert push(run).returncode == 0
    assert git(remote, "rev-parse", "main") == before


def test_plain_push(tmp_path):
    remote, _, run = setup(tmp_path)
    put(run, "data/swpa-archive/b.json", "new\n")
    assert push(run).returncode == 0
    assert git(remote, "show", "main:data/swpa-archive/b.json") == "new"


def test_branch_moved_by_a_merge(tmp_path):
    """The merged branch started before the shallow clone's only commit; leftover edits must not block the replay."""
    remote, other, run = setup(tmp_path)
    git(other, "checkout", "-q", "feature")
    commit(other, "feature.txt", "x\n")
    git(other, "checkout", "-q", "main")
    git(other, "merge", "-q", "--no-ff", "-m", "merge", "feature")
    git(other, "push", "-q", "origin", "main")
    put(run, "data/swpa-archive/b.json", "new\n")
    put(run, "code.txt", "edited, not archived\n")
    r = push(run)
    assert r.returncode == 0, r.stderr
    assert git(remote, "show", "main:data/swpa-archive/b.json") == "new"
    assert git(remote, "show", "main:feature.txt") == "x"
    assert git(remote, "show", "main:code.txt") == "2"
    assert git(remote, "diff", "--name-only", "main~1", "main") == "data/swpa-archive/b.json"


def test_other_run_archived_the_same_thing(tmp_path):
    remote, other, run = setup(tmp_path)
    commit(other, "data/swpa-archive/b.json", "new\n")
    git(other, "push", "-q", "origin", "main")
    before = git(remote, "rev-parse", "main")
    put(run, "data/swpa-archive/b.json", "new\n")
    assert push(run).returncode == 0
    assert git(remote, "rev-parse", "main") == before


def test_conflict_fails_without_touching_the_branch(tmp_path):
    remote, other, run = setup(tmp_path)
    commit(other, "data/reports/a.json", "theirs\n")
    git(other, "push", "-q", "origin", "main")
    before = git(remote, "rev-parse", "main")
    put(run, "data/reports/a.json", "ours\n")
    r = push(run)
    assert r.returncode == 1 and "::error::" in r.stdout
    assert git(remote, "rev-parse", "main") == before


def test_gives_up_when_every_push_is_refused(tmp_path):
    remote, _, run = setup(tmp_path)
    hook = remote / "hooks" / "pre-receive"
    hook.write_text("#!/bin/sh\nexit 1\n")
    hook.chmod(0o755)
    put(run, "data/swpa-archive/b.json", "new\n")
    r = push(run)
    assert r.returncode == 1 and "after 5 tries" in r.stdout


def tar_of(tmp_path, files, links=()):
    out = tmp_path / "run-data.tar"
    with tarfile.open(out, "w") as t:
        for name, text in files.items():
            m = tarfile.TarInfo(name)
            m.size = len(text.encode())
            t.addfile(m, io.BytesIO(text.encode()))
        for name, to in links:
            m = tarfile.TarInfo(name)
            m.type, m.linkname = tarfile.SYMTYPE, to
            t.addfile(m)
    return out


def take(tar, checkout):
    return subprocess.run([sys.executable, str(ROOT / "backend" / "take_archive.py"), str(tar), str(checkout)], capture_output=True, text=True)


def test_the_archive_job_takes_the_new_files(tmp_path):
    remote, other, run = setup(tmp_path)
    commit(other, "feature.txt", "x")  # merged while the collector was busy
    git(other, "push", "-q", "origin", "main")
    r = take(tar_of(tmp_path, {"data/swpa-archive/a.json": "1\n", "data/swpa-archive/b.json": "2", "docs/data/norfork.json": "{}"}), run)
    assert r.returncode == 0 and "b.json" in r.stdout and "a.json" not in r.stdout, r.stdout + r.stderr
    assert push(run).returncode == 0
    assert git(remote, "diff", "--name-only", "main~1", "main") == "data/swpa-archive/b.json"


def test_the_archive_job_takes_nothing_else(tmp_path):
    run = tmp_path / "run"
    put(run, "data/reports/old.json", "1")
    bad = [".github/workflows/x.yml", "data/swpa-archive/../../code.json", "/tmp/evil.json", "data/regulations/beaver.json", "data/reports/run.sh", "data/reports/cut.json"]
    r = take(tar_of(tmp_path, {**{n: "{" if "cut" in n else "1" for n in bad}, "data/reports/good.json": "2", "data/forecast-archive/norfork-2026-12.json": "{}", "data/demand-weather/2026.json": "{}"}, [("data/reports/link.json", "/etc/passwd")]), run)
    assert r.returncode == 1 and r.stdout.count("::warning::") == len(bad) + 1
    assert sorted(str(f.relative_to(run)) for f in run.rglob("*") if f.is_file()) == [
        "data/demand-weather/2026.json", "data/forecast-archive/norfork-2026-12.json", "data/reports/good.json", "data/reports/old.json"]


def jobs():
    text = (ROOT / ".github" / "workflows" / "collect.yml").read_text().split("\njobs:\n")[1]
    return {j.split(":")[0].strip(): j for j in re.split(r"\n(?=  [a-z]+:\n)", "\n" + text) if j.strip()}


def test_the_feed_is_published_before_the_archive_is_pushed():
    j = jobs()
    assert "deploy-pages@" in j["publish"] and "archive" not in j["publish"] and "archive" not in j["alarm"].split("runs-on")[0]
    assert "push_archive.sh" in j["archive"] and "needs: [collect, publish]" in j["archive"]
    assert "!cancelled()" in j["archive"] and "needs.collect.result == 'success'" in j["archive"] and "needs.publish.result" not in j["archive"]


def test_a_pull_request_only_tries_the_collect_job():
    for name, text in jobs().items():
        off = "github.event_name != 'pull_request'" in text.split("runs-on")[0]
        assert off == (name in ("publish", "alarm", "archive")), name  # "alerts" needs "publish", so it is skipped with it


def test_the_job_that_reads_outside_sites_can_not_write():
    """SEC-02: packages and outside pages only where nothing can be changed, and every action and package fixed to one version."""
    j = jobs()
    assert set(j) == {"gate", "collect", "publish", "alerts", "alarm", "archive"}
    for name, text in j.items():
        assert "permissions:" in text and (name == "collect" or "pip install" not in text)
    assert ": write" not in j["collect"] + j["gate"] + j["alarm"]
    assert {n for n in j if "contents: write" in j[n]} == {"archive"}
    for f in (ROOT / ".github" / "workflows").glob("*.yml"):
        for use in re.findall(r"uses: (.*)", f.read_text()):
            assert re.fullmatch(r"[\w./-]+@[0-9a-f]{40} # v[\d.]+", use), f"{f.name}: {use}"
        assert "pip install" not in f.read_text().replace("pip install --require-hashes", "")
