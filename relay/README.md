# Ava Relay

Backend for the Ava Watch + iPhone apps. Runs on mattssoftware, talks to integrations
(GitHub, Notion, MacroFactor, MyFitnessPal), aggregates to four stats, pushes nudges.

## Build & run locally

```bash
cp relay.example.toml relay.toml
# edit relay.toml with your config
cargo run
```

Server listens on the `[server].bind` address from the config (default `127.0.0.1:7540`).

## Routes (V1)

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET  | `/health` | — | Liveness |
| POST | `/auth/apple` | — | Exchange SiwA identity token for API token |
| GET  | `/stats/today` | Bearer | The 4 gauges + streak for today |
| GET  | `/goals` | Bearer | List user goals |
| POST | `/goals` | Bearer | Create goal |
| DEL  | `/goals/:id` | Bearer | Delete goal |
| GET  | `/integrations` | Bearer | Connected providers + health |
| POST | `/oauth/:provider/start` | Bearer | Begin OAuth flow (iPhone only) |
| GET  | `/oauth/:provider/callback` | — | OAuth redirect landing |

Protected routes read `Authorization: Bearer <token>` where `<token>` is what
`/auth/apple` returned. Every request bumps `sessions.last_seen_at`.

## Deployment

Follows the `tap/deploy.sh` pattern (rsync + build on VPS). Add an
`ava-relay.service` systemd unit on mattssoftware that runs
`target/release/ava-relay` with `AVA_RELAY_CONFIG=/etc/ava/relay.toml`.
