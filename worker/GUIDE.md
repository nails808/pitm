# PITM Worker

```bash
cd worker
npx wrangler d1 create pitm-db
# set database_id in wrangler.toml
npx wrangler d1 execute pitm-db --remote --file=./schema.sql
npx wrangler secret put API_KEY
npx wrangler deploy
```
https://pitm-api.bittermusic.workers.dev
database_id = "1f30b583-a424-41b1-853c-3d48b2c85682"

## Resilience
- All handlers wrapped; JSON errors instead of opaque 500s
- `/health` checks D1
- Cron every 6h purges `harvest` rows older than **7 days**
- Optional Durable Object `LIVE` for `/ws` keystream fan-in

## Routes
`/collect` `/payload.js` `/heartbeat` `/pis` `/query` `/dossier` `/cookies` `/stats` `/burn` `/purge` `/health` `/ws`
