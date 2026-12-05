"""Validate actual Compose profile selection, without starting containers."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
env = dict(os.environ)
env.pop("COMPOSE_PROFILES", None)
env.pop("COMPOSE_FILE", None)
with tempfile.TemporaryDirectory() as directory:
    config = Path(directory) / "profiles.env"
    def services(profiles, override=None):
        config.write_text("COMPOSE_PROFILES=" + profiles + "\n")
        current = dict(env)
        if override is not None:
            current["COMPOSE_PROFILES"] = override
        return set(subprocess.check_output([
            "docker", "compose", "--env-file", str(config),
            "-f", "compose.yaml", "-f", "deploy/compose.portal-accounts.example.yaml",
            "config", "--services",
        ], cwd=root, env=current, text=True).splitlines())

    configured = services("postgres,redis,mailpit,pgweb,https,scheduler,workers")
    assert {"app", "web", "scheduler", "postgres", "redis", "mailpit",
            "pgweb", "caddy-local", "worker"} <= configured, configured
    assert not {"mysql", "mariadb", "node", "composer"} & configured, configured
    basic = services("")
    assert basic == {"app", "web", "scheduler"}, basic
    overridden = services("postgres,https", "redis")
    assert overridden == {"app", "web", "scheduler", "redis"}, overridden
print("Compose preserves dotenv/environment profiles and always starts integrated scheduler.")

# Integrated music exposes only the gateway; standalone Navidrome remains usable.
import json
def music_config(integrated):
    args = ["docker", "compose", "--env-file", "music.env.example", "-f", "compose.music.yaml"]
    if integrated:
        args += ["-f", "deploy/compose.music-accounts.example.yaml"]
    return json.loads(subprocess.check_output(args + ["config", "--format", "json"], cwd=root, env=env, text=True))
integrated = music_config(True)["services"]
assert not integrated["navidrome"].get("ports"), integrated["navidrome"]
assert integrated["music-gateway"]["ports"][0]["host_ip"] == "127.0.0.1"
assert integrated["music-gateway"]["ports"][0]["target"] == 8080
assert "music-gateway" not in music_config(False)["services"]
print("Integrated music publishes only the gateway; standalone stack is preserved.")

# make down and reset-project tear down every profile ("*"), not a hand-kept list that drifts
# from compose.yaml (same rule as Laravel Foundry).
make = (root / "Makefile").read_text(encoding="utf-8")
assert "down: export COMPOSE_PROFILES := *" in make
for script in ("Makefile", "scripts/reset-project.sh", "scripts/reset-project.ps1"):
    text = (root / script).read_text(encoding="utf-8")
    assert "--profile workers --profile" not in text and "--profile dev --profile" not in text \
        and "'dev','workers'" not in text, script + " keeps a fixed profile list"
assert "--profile '*' down --volumes" in (root / "scripts/reset-project.sh").read_text()
print("Teardown covers every Compose profile.")

# The host override joins the portal's files when each command runs (scripts/compose-host.sh):
# on a fresh clone `make up` generates it after reading the Makefile, and must still apply it.
import shutil
with tempfile.TemporaryDirectory() as directory:
    project = Path(directory)
    shutil.copy(root / "compose.yaml", project)
    (project / "scripts").mkdir()
    shutil.copy(root / "scripts" / "compose-host.sh", project / "scripts")
    render = lambda: json.loads(subprocess.check_output(
        ["sh", "scripts/compose-host.sh", "config", "--format", "json"], cwd=project, env=env, text=True))
    assert "user" not in render()["services"]["app"] or render()["services"]["app"]["user"] != "4242:4242"
    (project / "compose.override.yaml").write_text("services:\n  app:\n    user: \"4242:4242\"\n")
    assert render()["services"]["app"]["user"] == "4242:4242"
make = (root / "Makefile").read_text(encoding="utf-8")
assert "DC := sh scripts/compose-host.sh $(DC_FILES)" in make and "wildcard compose.override.yaml" not in make
print("The host override applies from the first make up.")
