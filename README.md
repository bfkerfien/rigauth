# Rigauth

Rigauth is the Triglavian Consortium's web application. It is hosted on the application server and accessed through a browser at `https://auth.triglavianconsortium.com` and `https://triglavianconsortium.com`.

## Core runtime

The root application is an independent Laravel web runtime with:
- PHP-FPM and Nginx web serving
- MariaDB persistence
- Redis-backed queues
- Dedicated worker and scheduler services
- EVE Online SSO sign-in and encrypted character token storage
- A health endpoint at `/up`

The application core lives at the repository root. Existing feature source directories are preserved and are not changed by core-runtime work.

## Configuration

Copy `.env.example` to `.env` and configure:
- `APP_URL` and `RIGAUTH_DOMAIN`
- `DB_PASSWORD` and `DB_ROOT_PASSWORD`
- `EVE_SSO_CLIENT_ID`, `EVE_SSO_CLIENT_SECRET`, and `EVE_SSO_REDIRECT_URI`
- `EVE_SSO_SCOPES` as a space-separated list
- `RIGAUTH_ADMIN_CHARACTER_IDS` as comma-separated character IDs

Keep `.env`, credentials, encryption keys, and production data out of Git.

## Deployment

The new core stack has its own deployment entry point:

```bash
cd /opt/rigauth
sudo bash deploy/deploy-rigauth-core.sh
```

The script deploys the web service, database, Redis, worker, and scheduler using the root `docker-compose.yml`. It checks out `main`, refuses a dirty working tree, applies core migrations, optimizes the application, and checks the HTTP health endpoint.

The first run creates `.env.example` as `.env` if no environment file exists, then stops so production settings can be supplied. It does not overwrite an existing environment file or database volume.

## Scope

Core changes belong in the root application, `bootstrap/`, `config/`, `routes/`, `app/`, `database/migrations/`, and deployment infrastructure. Feature application source is intentionally left untouched during core work.
