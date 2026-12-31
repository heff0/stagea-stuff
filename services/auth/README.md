# Keycloak OIDC IdP (`services/auth/`)

Stagea's identity provider: Keycloak (official `quay.io/keycloak/keycloak` image,
pinned) with PostgreSQL. Production runs it as `auth` + `auth-db` in
`infra/compose.yaml` at `https://auth.stageastuff.com` with no host ports.

## Realm

[`realm-stagea.json`](./realm-stagea.json) is imported automatically on first
boot (`--import-realm`) into a fresh database. It creates:

- Realm `stagea`
- Clients `shell-client`, `forum-client`, `wiki-client`, `blog-client`,
  `shop-client`, `parts-client`
- Per-client roles (`admin`, `editor`, `moderator`, `user`, `member` as
  applicable) and realm role `global-admin`
- Groups `global-admins`, `forum-admins`, `wiki-admins`, `wiki-editors`,
  `blog-admins`, `shop-admins`, `parts-admins`
- A `groups` mapper on every client so `groups` appears in tokens (required by
  `shell/src/lib/auth.ts`)

`shell-client` is a public PKCE client. The other clients are confidential;
Keycloak generates their client secrets on first import. Retrieve/rotate them
in the Keycloak admin console under **Clients → client → Credentials** and store
them in the vault. The realm import only runs when the `stagea` realm does not
already exist — later edits belong in the admin console / realm export.

Bootstrap admin credentials come from `AUTH_ADMIN_USERNAME` /
`AUTH_ADMIN_PASSWORD` in `infra/.env` (master realm admin, used for the admin
console at `/admin/`). It is not a `stagea` realm user; create community users
in the `stagea` realm after first login.

## Local development

```bash
docker compose -f services/auth/compose.yaml up -d
curl -fsS http://localhost:18080/realms/stagea/.well-known/openid-configuration
```

Local admin console: `http://localhost:18080/admin/` (`admin` /
`stagea-dev-only`, dev-only defaults). Teardown with
`docker compose -f services/auth/compose.yaml down -v`.

## Production notes

- `KC_DB`, `KC_DB_URL`, admin, and hostname are set in `infra/compose.yaml`;
  `KC_HOSTNAME=https://auth.stageastuff.com` and `KC_PROXY_HEADERS=xforwarded`
  make Keycloak issue public HTTPS issuer/redirect URLs behind Caddy.
- Secrets live only in `infra/.env` (0600 on the host), never in this repo.
- Backups: `infra/backup.sh` adds an `auth-postgres.sql` logical dump plus the
  `auth_db_data` volume; restore with `infra/restore.sh`.
