# Divine Reign

Divine Reign is a native Rigauth module for belt-ratting operations and exploration-session tracking.

The canonical deployed source is maintained with the rest of the application under `custom/seat-web`. The historical files in this directory are reference material only and are not copied into production.

The module supports character-scoped ratting sessions, bounty journal attribution, asset snapshots, event records, session history, ship-performance statistics, and exploration inventory snapshots.

All releases are performed through the single application deployment:

```bash
cd /opt/rigauth
sudo bash deploy/deploy-rigauth.sh
```

Do not deploy this module separately or apply the archived patch.
