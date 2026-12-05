# Harvest Worker

```bash
npx wrangler d1 create harvest-db
# set database_id in wrangler.toml
npx wrangler d1 execute harvest-db --remote --file=./schema.sql
npx wrangler secret put API_KEY
npx wrangler deploy
```

Routes: `/collect`, `/payload.js`, `/heartbeat`, `/pis`, `/query`, `/dossier`, `/burn`, `/stats`

Optional: R2 bucket binding, `ENCRYPT_AT_REST=1`
