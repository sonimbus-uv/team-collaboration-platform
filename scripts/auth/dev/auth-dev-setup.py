"""Provision local development material without overwriting existing configuration."""

import base64
import hashlib
import json
import os
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import quote


def write_private(path, content):
    with path.open("x", encoding="utf-8") as output:
        output.write(content)
    path.chmod(0o600)


def main():
    os.umask(0o077)
    project = Path(sys.argv[1]).resolve()
    env_path = Path(os.environ.get("AUTH_RUNTIME_ENV", Path.home() / ".local/share/sonimbus-auth.env"))
    if not env_path.is_absolute():
        raise ValueError("AUTH_RUNTIME_ENV must be an absolute path.")
    if not env_path.exists() and (project / "services/auth/.env").exists():
        raise ValueError("Migrate the existing Auth configuration before generating new material.")
    if env_path.exists():
        print("Existing Auth configuration preserved.")
        return
    infra = project / "infrastructure/.env"
    if not infra.is_file():
        raise ValueError("Missing infrastructure/.env; provision the development VM first.")

    result = subprocess.run(
        [
            "docker", "compose", "--env-file", str(infra),
            "-f", str(project / "infrastructure/compose.yaml"),
            "config", "--format", "json",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode:
        raise ValueError(
            "Cannot resolve Compose configuration; check Docker and infrastructure/.env."
        )
    services = json.loads(result.stdout)["services"]

    def encode(value):
        return quote(str(value), safe="")

    pg = services["postgres"]["environment"]
    redis = services["redis"]["environment"]
    database_url = (
        "postgres://auth_service:"
        f"{encode(services['postgres-init']['environment']['AUTH_DB_PASSWORD'])}"
        f"@postgres:5432/{encode(pg['POSTGRES_DB'])}"
    )
    redis_url = (
        f"redis://:{encode(redis['REDIS_PASSWORD'])}@redis:6379/0"
    )
    template = (project / "services/auth/.env.example").read_text(encoding="utf-8")

    root = Path.home() / ".local/share"
    root.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="sonimbus-auth-dev-", dir=root))
    print(f"Development material directory: {folder}")

    def openssl(*args):
        completed = subprocess.run(["openssl", *args], capture_output=True, check=False)
        if completed.returncode:
            raise ValueError(
                "OpenSSL provisioning failed; inspect the development material directory."
            )
        return completed.stdout

    openssl("genpkey", "-algorithm", "ED25519", "-out", str(folder / "jwt-private.pem"))
    public_der = openssl(
        "pkey", "-in", str(folder / "jwt-private.pem"),
        "-pubout", "-outform", "DER",
    )
    if len(public_der) != 44 or not public_der.startswith(
        bytes.fromhex("302a300506032b6570032100")
    ):
        raise ValueError("Unexpected Ed25519 public key format.")
    kid = "dev-" + secrets.token_hex(8)
    public_x = base64.urlsafe_b64encode(public_der[12:]).decode().rstrip("=")
    write_private(
        folder / "jwt-public-jwks.json",
        json.dumps(
            {
                "keys": [
                    {
                        "kty": "OKP",
                        "crv": "Ed25519",
                        "use": "sig",
                        "alg": "EdDSA",
                        "kid": kid,
                        "x": public_x,
                    }
                ]
            },
            indent=2,
        ) + "\n",
    )

    credentials = {}
    for name in ("core", "files", "reports"):
        token = "svc_" + secrets.token_urlsafe(32)
        write_private(folder / f"{name}.token", token + "\n")
        credentials[name] = {
            "enabled": True,
            "permissions": ["sessions:check"],
            "active_sha256": hashlib.sha256(token.encode()).hexdigest(),
            "previous": None,
        }
    write_private(
        folder / "internal-credentials.json",
        json.dumps(credentials, indent=2) + "\n",
    )

    values = {
        "DATABASE_URL": database_url,
        "REDIS_URL": redis_url,
        "AUTH_LOGIN_ENABLED": "false",
        "AUTH_INTERNAL_ENABLED": "true",
        "AUTH_INTERNAL_ADDR": "127.0.0.1:3443",
        "AUTH_INTERNAL_ALLOWED_CIDRS": "127.0.0.1/32",
        "AUTH_INTERNAL_CREDENTIALS_PATH": "/run/auth-material/internal-credentials.json",
        "AUTH_JWT_PRIVATE_KEY_PATH": "/run/auth-material/jwt-private.pem",
        "AUTH_JWT_JWKS_PATH": "/run/auth-material/jwt-public-jwks.json",
        "AUTH_JWT_ACTIVE_KID": kid,
        "AUTH_JWT_ISSUER": "https://auth.example.invalid",
        "AUTH_JWT_AUDIENCES": "sonimbus-core,sonimbus-files,sonimbus-auth,sonimbus-reports",
        "AUTH_REGISTRATION_CODE_HMAC_SECRET": secrets.token_hex(32),
        "AUTH_RECIPIENT_HMAC_SECRET": secrets.token_hex(32),
        "AUTH_PASSWORD_RESET_HMAC_SECRET": secrets.token_hex(32),
        "AUTH_CONTACT_EMAIL_HMAC_SECRET": secrets.token_hex(32),
        "AUTH_CONTACT_EMAIL_ENABLED": "false",
        "AUTH_SECURITY_NOTIFICATIONS_ENABLED": "false",
        "AUTH_PASSWORDS_ENABLED": "false",
        "EMAIL_PROVIDER": "mailpit",
        "MAILPIT_SMTP_HOST": "mailpit",
        "MAILPIT_SMTP_PORT": "1025",
        "TRUSTED_PROXY_IPS": "172.30.250.2",
        "REQUIRE_TRUSTED_PROXY": "true",
    }
    lines, written = [], set()
    for line in template.splitlines():
        key, separator, _ = line.partition("=")
        if separator and key in values:
            lines.append(f"{key}={json.dumps(values[key])}")
            written.add(key)
        else:
            lines.append(line)
    lines.extend(
        f"{key}={json.dumps(value)}"
        for key, value in values.items()
        if key not in written
    )

    for path in folder.iterdir():
        path.chmod(0o600)
    env_path.parent.mkdir(parents=True, exist_ok=True)
    write_private(env_path, "\n".join(lines) + "\n")
    print("Auth configuration created; login remains disabled by default.")
    print("Service tokens are in core.token, files.token and reports.token; do not share or commit them.")
    print("Next: bash scripts/auth/dev/start-auth-dev.sh after preparing mounts and selecting an image")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError):
        # Parser and subprocess details may contain secrets; keep diagnostics generic.
        print(
            "Setup failed. Check tools, Compose configuration and file permissions. "
            "Existing configuration was not overwritten. Generated material, if any, "
            "remains in the reported directory for inspection.",
            file=sys.stderr,
        )
        sys.exit(1)
