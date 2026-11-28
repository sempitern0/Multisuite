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
