"""Production mode (docs/ENVIRONMENTS.md § Producción) without building or starting anything.

production.env switches `make up` to the release images through deploy/compose.production.yaml:
no mounted source, no development tools, nothing published beyond loopback, forward migrations
instead of the development bootstrap. `scripts/production.sh init` prepares the files once and
never replaces a secret.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
env = {k: v for k, v in os.environ.items() if not k.startswith(("COMPOSE_", "MULTISUITE_")) and k != "MAKEFLAGS"}

with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    for name in ("Makefile", "compose.yaml", ".env.example", "production.env.example"):
        shutil.copy(root / name, work)
    for name in ("deploy", "scripts", "docker"):
        shutil.copytree(root / name, work / name)
    (work / "app").mkdir()
    shutil.copy(root / "app" / ".env.example", work / "app" / ".env.example")

    def make(*args):
        return subprocess.run(["make", "-n", *args, "HOST_PREPARE=true", "PREFLIGHT_SCRIPT=true", "STATUS_SCRIPT=true"],
                              cwd=work, env=env, capture_output=True, text=True).stdout

    # Development stays as it was.
    shutil.copy(work / ".env.example", work / ".env")
    development = make("up")
    assert "compose.production.yaml" not in development and "portal:dev-bootstrap" in development, development

    # init: files created once, secrets generated, the database password shared, nothing replaced.
    (work / ".env").unlink()
    run = lambda: subprocess.run(["sh", "scripts/production.sh", "init"], cwd=work, env=env, capture_output=True, text=True)
    result = run()
    assert result.returncode == 0, result.stdout + result.stderr
    read = lambda name: dict(re.findall(r"^([A-Z_]+)=(.*)$", (work / name).read_text(), re.M))
    app, compose_env = read("app.production.env"), read(".env")
    assert app["APP_ENV"] == "production" and app["APP_DEBUG"] == "false" and app["DB_CONNECTION"] == "pgsql"
    assert re.fullmatch(r"base64:[A-Za-z0-9+/]{43}=", app["APP_KEY"]) and re.fullmatch(r"base64:[A-Za-z0-9+/]{43}=", app["NAS_FILES_KEY"])
    assert app["APP_KEY"] != app["NAS_FILES_KEY"]
    assert app["DB_PASSWORD"] == compose_env["DB_PASSWORD"] != "local-only-change-me" and len(app["DB_PASSWORD"]) >= 20
    assert compose_env["COMPOSE_PROFILES"] == "postgres" and oct((work / "app.production.env").stat().st_mode)[-3:] == "600"
    assert run().returncode == 0 and read("app.production.env")["APP_KEY"] == app["APP_KEY"], "init replaced a secret"
    weak = work / ".env"
    weak.write_text(weak.read_text().replace(compose_env["DB_PASSWORD"], "local-only-change-me"))
    assert run().returncode != 0
    weak.write_text(weak.read_text().replace("local-only-change-me", compose_env["DB_PASSWORD"]))
    print("PASS production init: files once, generated secrets, shared database password")

    # Production mode: the release overlay, forward migrations, no development NAS or bootstrap.
    with open(work / "production.env", "a") as handle:
        handle.write("MULTISUITE_RELEASE=abc123\n")
    production = make("up")
    assert "-f deploy/compose.production.yaml" in production and "migrate --force" in production, production
    assert "portal:dev-bootstrap" not in production and "compose.nas-dev.yaml" not in production, production
    assert "prod-build" in make("build")

    rendered = subprocess.run(["sh", "scripts/compose-host.sh", "-f", "deploy/compose.production.yaml",
                               "-f", "deploy/compose.portal-accounts.example.yaml", "config", "--format", "json"],
                              cwd=work, env=dict(env, MULTISUITE_RELEASE="abc123"), capture_output=True, text=True)
    assert rendered.returncode == 0, rendered.stderr
    services = json.loads(rendered.stdout)["services"]
    assert set(services) == {"app", "web", "postgres", "worker", "scheduler"}, sorted(services)
    for name in ("app", "worker", "scheduler"):
        service = services[name]
        assert service["image"] == "multisuite-app:abc123" and "build" not in service, service
        assert service["environment"]["APP_ENV"] == "production" and service["environment"]["APP_DEBUG"] == "false"
        assert not any(v.get("type") == "bind" for v in service.get("volumes", [])), service["volumes"]
    assert services["web"]["image"] == "multisuite-web:abc123"
    for name, service in services.items():
        for port in service.get("ports", []):
            assert port.get("host_ip") == "127.0.0.1", (name, port)
    assert services["web"]["networks"]["accounts"]["aliases"] == ["multisuite-portal-web"]
    print("PASS production mode: release images, no source mounts or tools, loopback only")
