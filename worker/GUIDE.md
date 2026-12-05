# Harvest Worker — deploy guide

## Prerequisites
- Cloudflare account
- Node.js 18+
- Wrangler: `npm i -g wrangler` then `wrangler login`

## Create D1 + deploy
```bash
cd worker
npx wrangler d1 create harvest-db
```
Copy the `database_id` into `wrangler.toml`.

```bash
npx wrangler d1 execute harvest-db --remote --file=./schema.sql
npx wrangler secret put API_KEY
# enter a long random string — same value used on every Pi and in the Electron app

# optional Telegram alerts for creds/tokens
npx wrangler secret put TG_TOKEN
npx wrangler secret put TG_CHAT

npx wrangler deploy
```

Note the worker URL (`https://harvest-api.<subdomain>.workers.dev`).

## Endpoints
| Path | Auth | Purpose |
|------|------|---------|
| `POST /collect` | none | Browser beacon ingest |
| `POST /heartbeat` | API key | Pi online status |
| `GET /pis` | API key | List Pis + online flag |
| `GET /query` | API key | Filter harvest rows |
| `GET /stats` | API key | Aggregates |

Query params for `/query`: `site`, `tid`, `type`, `pi`, `since`, `until`, `q`, `limit`.
