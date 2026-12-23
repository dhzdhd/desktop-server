# desktop-server

Docker Compose setup for a personal server on Hetzner, provisioned with OpenTofu, configured with Ansible, and backed up to Backblaze B2.

## Services

| Service                 | Host                                       | Purpose                                               | Login    |
| ----------------------- | ------------------------------------------ | ----------------------------------------------------- | -------- |
| Traefik                 | `traefik.dhzdhd.dev`                       | Reverse proxy, TLS (Let's Encrypt via Cloudflare DNS) | Authelia |
| Authelia                | `auth.dhzdhd.dev`                          | Identity provider (OIDC) and forward auth             |          |
| Homepage                | `home.dhzdhd.dev`                          | Dashboard                                             | Authelia |
| Papra                   | `doc.dhzdhd.dev`                           | Document archive                                      | OIDC     |
| Vaultwarden             | `vault.dhzdhd.dev`                         | Password manager                                      | OIDC     |
| Kutt                    | `link.dhzdhd.dev`                          | URL shortener                                         | OIDC     |
| Immich                  | `media.dhzdhd.dev`                         | Photos                                                | OIDC     |
| Tome                    | `books.dhzdhd.dev`                         | Ebook library and reader (SQLite)                     | OIDC     |
| Karakeep                | `bookmarks.dhzdhd.dev`                     | Bookmarks and search (SQLite, Meilisearch)            | OIDC     |
| Miniflux                | `rss.dhzdhd.dev`                           | RSS reader (Postgres)                                 | OIDC     |
| Kapowarr                | `comics.dhzdhd.dev`                        | Comic library                                         | Authelia |
| qBittorrent             | `torrents.dhzdhd.dev`                      | Torrent client                                        | Authelia |
| Dufs                    | `fs.dhzdhd.dev`                            | WebDAV file server                                    | Authelia |
| Grafana                 | `grafana.dhzdhd.dev`                       | Dashboards                                            | OIDC     |
| Prometheus, Loki, Alloy | `prometheus.`, `loki.`, `alloy.dhzdhd.dev` | Metrics, logs, collector                              | Authelia |
| Backrest                | `backup.dhzdhd.dev`                        | Backup UI and scheduler (restic to B2)                | Authelia |

Supporting containers: Postgres (Authelia, Kutt, Immich, Miniflux databases), Redis, Meilisearch (for Karakeep), Sablier (on-demand container start/stop), FlareSolverr (Cloudflare challenge solver for Kapowarr), node_exporter, cAdvisor.

## Setup

### Prerequisites

Run the infrastructure steps on a Linux machine with Docker and `bash`. OpenTofu and Ansible don't need to be installed on the host: they run inside the `iac/opentofu/Dockerfile` image through `iac/opentofu/tofu-docker.sh`. Your user must be in the `docker` group (`sudo usermod -aG docker $USER`, then log in again).

- A Hetzner Cloud API token (`HCLOUD_TOKEN`).
- A Cloudflare API token with DNS edit rights.
- A Backblaze B2 master application key (`B2_APPLICATION_KEY_ID`, `B2_APPLICATION_KEY`). The platform root uses it to create the backup bucket and key.
- A B2 bucket for OpenTofu state, plus an application key scoped to it. Its endpoint looks like `s3.us-west-004.backblazeb2.com`.
- A Gmail address and app password (Authelia sends email through it).

### 1. OpenTofu state (Backblaze B2)

Copy `iac/opentofu/.example.env` to `iac/opentofu/.env` and fill in:

- `TF_STATE_BUCKET`, `TF_STATE_ENDPOINT`
- `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (the state key)
- `B2_APPLICATION_KEY_ID`, `B2_APPLICATION_KEY` (the master key)
- `HCLOUD_TOKEN`, `CLOUDFLARE_API_TOKEN`

State is kept per root, under `platform/`, `clouds/hetzner/`, and `clouds/azure/`. There is no state locking, since B2 doesn't support it, so run applies from one machine only.

OpenTofu runs in the container. The container loads `iac/opentofu/.env` itself and mounts the repo at its real path, so relative paths such as the root `.env` still resolve. It also mounts `~/.ssh` (the Hetzner key is written there) and the Docker socket, which the digest step uses. The wrapper disables SELinux labels for that container so it can reach the socket.

### 2. Platform root (backup bucket, secrets)

Add these to the root `.env` before the first apply. OpenTofu refuses to run until they're set:

- `AUTHELIA_NOTIFIER_SMTP_USERNAME`, `AUTHELIA_NOTIFIER_SMTP_PASSWORD`
- `CF_DNS_API_TOKEN`
- `EMAIL` (Let's Encrypt contact)

Then:

```sh
cd iac/opentofu
./tofu-docker.sh . ./tofu-init.sh platform
./tofu-docker.sh platform tofu plan
./tofu-docker.sh platform tofu apply
```

This creates the B2 backup bucket and Backrest's key, and generates the rest of the root `.env`: random secrets, database names and passwords, OIDC client secrets, and `pbkdf2-sha512` digests. Digests are produced and checked with Authelia's own image (`authelia/authelia:4.39`) through `platform/scripts/pbkdf2_digest.py`, so Docker must be running. The generated values are stable across applies.

> [!WARNING]
> Back up the root `.env` somewhere outside this server. It holds `BACKREST_REPO_PASSWORD`, the restic repo password. Without it, the Backblaze backups can't be decrypted or restored. The OpenTofu state for `platform/` (in B2 under `platform/terraform.tfstate`) also contains this password, so keep that bucket and its key safe too.

### 3. Hetzner server

```sh
cd iac/opentofu
./tofu-docker.sh . ./tofu-init.sh clouds/hetzner
./tofu-docker.sh clouds/hetzner tofu plan
./tofu-docker.sh clouds/hetzner tofu apply
```

This creates a CX23 in `nbg1` running Ubuntu 24.04, a firewall (22, 80, 443), a primary IP, a `dhzdhd` user with sudo, and a new SSH keypair at `~/.ssh/hetzner`. It also updates the Cloudflare `dhzdhd.dev` A record and runs the Ansible playbooks against the server.

### 4. Authelia users

Create `data/authelia/users.yml` (see `data/authelia/users.sample.yml`), with an Argon2 hash for each user:

```sh
docker run --rm authelia/authelia:4.39 authelia crypto hash generate argon2 --password 'your-password'
```

Ansible copies this file to the server.

### 5. Deploy

The Ansible playbook runs as part of step 3. It:

- installs Docker, `sqlite3`, and `python3-cryptography`
- copies `.env` and `users.yml`
- creates the Authelia OIDC signing key on the server (`data/authelia/secrets/oidc/jwks/private.pem`, generated once)
- starts the stack with `docker compose`
- sets the server timezone to UTC
- schedules four daily dumps at 21:00 UTC (02:30 IST): Postgres (`pg_dumpall`), and SQLite `.backup` copies of Vaultwarden, Tome, and Karakeep

## Backups

All backup schedules run on UTC.

| What                        | Where                              | When (UTC)         | When (IST)  |
| --------------------------- | ---------------------------------- | ------------------ | ----------- |
| Postgres dump               | `data/backups/postgres.sql`        | 21:00 daily (cron) | 02:30 daily |
| Vaultwarden database        | `data/backups/vaultwarden.sqlite3` | 21:00 daily (cron) | 02:30 daily |
| Tome database               | `data/backups/tome.sqlite3`        | 21:00 daily (cron) | 02:30 daily |
| Karakeep database           | `data/backups/karakeep.sqlite3`    | 21:00 daily (cron) | 02:30 daily |
| Backblaze upload (Backrest) | B2, restic, encrypted              | 21:30 daily        | 03:00 daily |

The Backrest upload covers Vaultwarden, Papra, dufs, Immich media, Authelia, Traefik certificates, Homepage, Kutt, Tome (`data/tome`, including the books and covers), Karakeep (`data/karakeep`), Backrest config, the dumps, `.env`, and Grafana. It keeps the last 5 snapshots.

Notes on the new services:

- **Miniflux** has no separate file. Its data is in the `miniflux` Postgres database, which the `pg_dumpall` dump includes.
- **Karakeep's Meilisearch index** (`data/karakeep/meilisearch`) is uploaded as-is.
- **Karakeep's job queue** (`queue.db`) isn't dumped. It only holds pending background jobs, so losing it means some pending jobs (for example crawls) need to be started again.
