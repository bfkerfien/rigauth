# Potchven Finance schema reset

Run `sudo bash ./install-finances-schema.sh` from the repository root on the SeAT host.

The installer backs up the full SeAT database, drops **only** tables whose names start with `fin_`, and recreates the complete finance schema. It does not touch SeAT users, characters, tokens, assets, Asset Manager, or any other non-finance table.

This is a destructive reset of all previous Potchven Finance data. It is intended for a clean rebuild. After installation, configure the three active character owners, corporation owner (default EVE ID 98843282), and encrypted EVE refresh-token credentials before running `deploy-finances-seat-sync.sh`. The worker requires the existing private `TOKEN_ENCRYPTION_KEY`, EVE client ID, and EVE client secret; these secrets must stay on the server and must never be committed.

Schema tables: owners, OAuth credentials, wallet snapshots/entries, asset snapshots/items, sync state, app settings, site events/payouts, SRP obligations, and ISK/hour sessions.
