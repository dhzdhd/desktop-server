import hashlib
import json
import os
import subprocess
import sys

AUTHELIA_IMAGE = "authelia/authelia:4.39"


def authelia(*args):
    return subprocess.run(
        ["docker", "run", "--rm", AUTHELIA_IMAGE, "authelia", *args],
        capture_output=True,
        text=True,
    )


def is_valid(password, digest):
    return authelia("crypto", "hash", "validate", "--password", password, "--", digest).returncode == 0


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(1)


def main():
    query = json.load(sys.stdin)
    password = query["password"]
    cache_dir = query["cache_dir"]
    cache_file = os.path.join(cache_dir, hashlib.sha256(password.encode()).hexdigest())

    digest = None
    if os.path.exists(cache_file):
        with open(cache_file) as f:
            digest = f.read().strip()
        if not is_valid(password, digest):
            digest = None

    if digest is None:
        result = authelia("crypto", "hash", "generate", "pbkdf2", "--variant", "sha512", "--no-confirm", "--password", password)
        if result.returncode != 0:
            fail(f"authelia hash generation failed: {result.stderr.strip()}")
        matches = [line.strip() for line in result.stdout.splitlines() if line.strip().startswith("Digest:")]
        if not matches:
            fail("authelia output contained no digest")
        digest = matches[-1].split("Digest:", 1)[1].strip()
        if not is_valid(password, digest):
            fail("generated digest failed authelia validation")
        os.makedirs(cache_dir, exist_ok=True)
        fd = os.open(cache_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(digest)

    print(json.dumps({"digest": digest}))


if __name__ == "__main__":
    main()
