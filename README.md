# Rigauth

Rigauth is the Triglavian Consortium operations application. The repository's `main` branch is the single source of truth for the application, its modules, deployment configuration, and background-process code.

## Application modules

The unified application includes:

- Fittings and doctrine tools
- Reactions planning and production data
- Planetary Industry planning
- Market and comparison tools
- Potchven Finances
- Mining Ledger
- Triglavian Cookbook
- Divine Reign ratting and exploration tracking
- Regional Exploration maps, signatures, scans, and infrastructure
- Asset Manager
- Crane and Bustard production planning
- Triglavian administration
- Restricted deployment controls

All application modules use the same authenticated application session. The Buyback service remains separately deployed and is not part of this application release.

## Deployment

There is one deployment entry point. It always fast-forwards `main` and deploys the complete application as one release.

### Initial unified deployment and deployment-control setup

On the application host:

```bash
cd /opt/rigauth
sudo bash deploy/deploy-server-button.sh
```

This installs the complete application and configures the restricted deployment control. The control remains limited to accounts linked to Ipowimo or Turaneau.

### Subsequent deployments

From the host:

```bash
cd /opt/rigauth
sudo bash deploy/deploy-rigauth.sh
```

Or use **Deploy Rigauth** inside the application.

The unified release:

1. Requires a clean checkout and fast-forwards `main`; it never switches to a module branch.
2. Creates a timestamped backup of the installed application packages and database before changing files or running migrations.
3. Installs the canonical application source, Asset Manager, ship-production package, and package configuration together.
4. Runs all registered database migrations without dropping existing records.
5. Verifies the routes, migrations, and background command registrations for the complete application.
6. Rebuilds application caches and restarts the front end, worker, and scheduler processes together.
7. Retains the backup under `/root/rigauth-deploy-<timestamp>`.

If a deployment fails after file installation, the script restores the previous application packages and restarts the application processes. Database migrations are not destructively rolled back; the pre-deployment database dump is retained in the backup directory.

## Planetary Industry data

Planetary Industry recipe rankings require the two CCP SDE JSONL exports `planetSchematics.jsonl` and `planetSchematicsTypeMap.jsonl`. After extracting the SDE archive on the application host, import them with:

```bash
cd /opt/seat-docker
# Run inside the front application container; replace the host path with the extracted SDE directory mounted in the container.
docker exec rigauth-front-1 php artisan assetmgr:import-planetary-sde /path/inside/container/to/extracted/sde
```

The importer searches nested directories, creates the expected SeAT tables when absent, and upserts schematic definitions and input/output mappings. It does not delete existing schematic records.

## Background processing

The application worker and scheduler are restarted as part of every unified deployment so that loaded code and scheduled work use the same release. Asset Manager's commands are registered by its application provider. Wallet journal collection, Finance ledger mirroring, and the 90-minute ISK/hour reconciliation run every 15 minutes when Asset Manager synchronization is enabled. Corporation asset and wallet-journal collection remain controlled by the existing corporation-sync feature flag.

Dedicated workers remain separate where a feature requires its own worker. The unified deployment updates the tracked worker code and restarts the configured worker services; it does not merge separate worker responsibilities.

## Source and secrets

- Commit application changes to `main` only.
- Keep production environment files, API credentials, tokens, and encryption keys on the host.
- Never commit generated credentials or production `.env` files.
- Existing database records are preserved; the deployment creates a database dump before applying migrations.
