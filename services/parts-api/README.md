# Directus Parts API (`services/parts-api/`)

Stagea's parts catalog / back-office API: Directus (official
`directus/directus` image, pinned) with PostgreSQL. Production runs it as
`parts` + `parts-db` in `infra/compose.yaml` at `https://parts.stageastuff.com`
with no host ports; uploads/extensions live in named volumes.

The first boot creates the admin user from `PARTS_ADMIN_EMAIL` and
`PARTS_ADMIN_PASSWORD` in `infra/.env`. `KEY` and `SECRET` are required by
Directus for session/field encryption — generate long random values and keep
them stable. Collections, roles, and API tokens are managed in the Directus
admin console (data in `parts-db`; schema changes are not stored in this repo
yet).

## Local development

```bash
docker compose -f services/parts-api/compose.yaml up -d
curl -fsS http://localhost:8055/server/health
```

Admin console: `http://localhost:8055/admin/` (`admin@stageastuff.com` /
`stagea-dev-only`, dev-only defaults). Teardown with
`docker compose -f services/parts-api/compose.yaml down -v`.

## Production notes

- Directus is an official image; do not build the `parts/` submodule.
- Backups: `infra/backup.sh` adds a `parts-postgres.sql` logical dump plus the
  `parts_db_data`, `parts_uploads`, and `parts_extensions` volumes; restore
  with `infra/restore.sh`.
- Shell wiring: `PARTS_API_URL` is passed to the shell container (optional;
  the shell renders unaffected when unset).
