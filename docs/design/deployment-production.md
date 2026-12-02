# Production instance on ecowattsense.co.uk

Production is a second copy of the stack. It runs on the same machine as staging, in its own folder, and follows the branch `main`. Staging follows `dev` and is described in `deployment-staging.md`. Read that file first.

## 1. What is separate

| Item | Staging | Production |
|---|---|---|
| Public address | `https://dev.ecowattsense.co.uk` | `https://ecowattsense.co.uk` |
| Branch | `dev` | `main` |
| Folder | its own clone | its own second clone |
| Compose project | `ecowattsense` | `ecowattsense-prod` (`COMPOSE_PROJECT_NAME` in its `.env`) |
| Front port | 8081 | another free port, for example 8082 (`ECOWATTSENSE_FRONT_PORT`) |
| Data | `./data` of its folder | `./data` of its own folder |
| Admin login and client key | own values | own values, never copied from staging |
| Settings file in the repo | `deploy/staging.env` | `deploy/production.env` |

The two stacks share nothing except the Docker engine and the tunnel. A different project name gives different container, network and image names, so one cannot replace the other.

## 2. First setup

1. Clone the repo into a new folder and switch to `main`: `git clone https://github.com/GCU-Sector-12/ecowattsense.git <folder>`, then `cd <folder> && git switch main`.
2. Create the settings: `cp .env.example .env`, then edit it. Set these keys by hand, they are never changed by the deploy script:
   - `COMPOSE_PROJECT_NAME=ecowattsense-prod`
   - `ECOWATTSENSE_FRONT_PORT` to a port that staging does not use.
   - `ECOWATTSENSE_FRONT_BIND` to the same address as staging, so the tunnel container can reach the front.
   - `ECOWATTSENSE_UID` and `ECOWATTSENSE_GID` to the output of `id -u` and `id -g`.
   - `EWS_ADMIN_USERNAME`, `EWS_ADMIN_PASSWORD` and `EWS_CLIENT_KEY`: new long random values, different from staging.
3. Create the data folder with the right owner: `mkdir -p data`.
4. Start it once: `ECOWATTSENSE_DEPLOY_BRANCH=main scripts/deploy.sh all`.
5. In Cloudflare Zero Trust, add the public hostname `ecowattsense.co.uk` to the existing tunnel. Set the service to `http://host.docker.internal:<production front port>`.
6. Check it (section 4).

## 3. Deploy

```bash
ECOWATTSENSE_DEPLOY_BRANCH=main scripts/deploy.sh auto --dry-run   # show what would be built
ECOWATTSENSE_DEPLOY_BRANCH=main scripts/deploy.sh                  # deploy now
```

- The script fetches `main`, applies `deploy/production.env` to `.env` and rebuilds only the service whose folder changed. It then fast-forwards the clone.
- A changed key `ECOWATTSENSE_DEVICES_DATA_SOURCE`, `ECOWATTSENSE_SUMMARY_DATA_SOURCE`, `ECOWATTSENSE_HISTORY_DATA_SOURCE` or `ECOWATTSENSE_SETTINGS_DATA_SOURCE` rebuilds `front`, because `docker-compose.yml` passes these keys as build arguments. Any changed key rebuilds `server`. `--dry-run` selects the same services as the real run and writes nothing.
- The clone must have `main` checked out. The script only fast-forwards the current branch and does not switch it. It checks this first: another branch or a detached HEAD stops it with exit code 2, also with `--dry-run`. Nothing is fetched or written before that check.
- A name that is not made of letters, digits and `. _ / -` stops the script with exit code 2, before any fetch.
- If `deploy/production.env` is missing on the branch, the log says `env: no deploy/production.env on branch main, nothing read` and the deploy goes on with the current `.env`.
- Secrets reach `.env` as on staging: on stdin, with the first line `# ews-env v1`. Production secrets are never sent by the staging workflow.
- The systemd timer and the staging workflow do not set the variable. They keep deploying `dev` in the staging folder. Nothing deploys production by itself.

## 4. Health check

```bash
curl -fsS http://<front bind>:<production front port>/api/health
curl -fsS https://ecowattsense.co.uk/api/health
docker compose ps
```

The first line tests the stack, the second tests the tunnel route as well.

## 5. Go back to the version before

1. Note the commit now: `git rev-parse --short HEAD`. The deploy log also prints `old..new` commits.
2. Check out the old commit: `git switch --detach <old commit>`.
3. Rebuild with `docker compose up -d --build`. Do not run `scripts/deploy.sh` now: it would fast-forward the clone to `main` again and undo the rollback.
4. Check the health (section 4).
5. When the fault is fixed on `main`, run `git switch main` and deploy again.

A rollback does not undo changes of the SQLite file. If a new version changed the database, restore the backup from before that deploy.

## 6. Back up the SQLite file

The file is `data/ecowattsense.db` in the production folder. Copy it with the SQLite online backup, not with `cp` while the server runs:

```bash
sqlite3 data/ecowattsense.db ".backup 'backup-$(date +%F).db'"
```

Keep the copy off the machine. Take one before every deploy that changes the database. A copy holds the keys and the data of the computers, so do not put it in the repo.

## 7. Not checked

- The setup steps were not run on the machine. The text follows the staging steps and the script tests.
- The second tunnel route was not created.
- The rollback steps and the backup command were not run.
- Whether the server image needs `sqlite3` installed on the host.
- The Windows release workflow change (version 1 and later gets the production address) was not run. CI runs the Windows tests on a pull request.
