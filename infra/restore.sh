#!/usr/bin/env bash
# Guided restore from a restic snapshot into a throwaway Compose project.
# Requires typing the snapshot ID to confirm. Never touches production volumes
# unless you deliberately set STAGEA_RESTORE_PROJECT=stagea (discouraged).
#
# Canonical drill: docs/deployment/production_plan.md §8 / scaling_plan.md §9
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./infra/restore.sh [--list] [--help] <snapshot-id>

  --list          restic snapshots (tag stagea)
  <snapshot-id>   Restore that snapshot into project STAGEA_RESTORE_PROJECT
                  (default: stagea-restore). You must type the snapshot ID again
                  to confirm.

Steps this script performs:
  1. restic restore into a staging directory
  2. Load volume tars into {project}_* named volumes
  3. Import wiki MariaDB, blog MySQL, auth/parts Postgres dumps
  4. Print verify checklist (forum post + wiki edit + blog post + auth/parts) and wall-clock hint

Does NOT:
  - Run compose down -v
  - Overwrite the live stagea project by default
  - Restore infra/.env (password manager)

After restore, bring the throwaway stack up:
  docker compose -p stagea-restore -f infra/compose.yaml --env-file infra/.env up -d
Then point a throwaway host / hosts file at it, or inspect via compose exec.

On a host where 80/443 are owned by another proxy (e.g. Coolify on the
production host), set STAGEA_RESTORE_SKIP_CADDY=1 so Caddy is not started.
EOF
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "$REPO_ROOT"

ENV_FILE="infra/.env"
COMPOSE_FILE="infra/compose.yaml"
STAGING="${STAGEA_BACKUP_STAGING:-/var/tmp/stagea-restore}"
PROJECT="${STAGEA_RESTORE_PROJECT:-stagea-restore}"
START_TS="$(date +%s)"

DO_LIST=0
SNAPSHOT=""

for arg in "$@"; do
  case "$arg" in
    --list) DO_LIST=1 ;;
    --help|-h) usage; exit 0 ;;
    -*)
      echo "error: unknown argument: $arg" >&2
      usage >&2
      exit 1
      ;;
    *)
      SNAPSHOT="$arg"
      ;;
  esac
done

fail() {
  echo "error: $*" >&2
  exit 1
}

env_get() {
  local key="$1"
  local line=""
  line="$(grep -E "^${key}=" "$ENV_FILE" | tail -n 1 || true)"
  [[ -n "$line" ]] || return 1
  local val="${line#*=}"
  val="${val%$'\r'}"
  if [[ "$val" == \"*\" && "$val" == *\" ]]; then
    val="${val#\"}"
    val="${val%\"}"
  elif [[ "$val" == \'*\' && "$val" == *\' ]]; then
    val="${val#\'}"
    val="${val%\'}"
  fi
  printf '%s' "$val"
}

load_env() {
  [[ -f "$ENV_FILE" ]] || fail "$ENV_FILE missing"
  # Parse only the keys restore.sh needs; do not source .env as shell code
  # (values such as PUBLIC_SITE_NAME=Stagea Community are unquoted spaces).
  local key val
  for key in RESTIC_REPOSITORY RESTIC_PASSWORD AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY \
    AWS_DEFAULT_REGION OBJECT_STORAGE_REGION RESTIC_PACK_SIZE; do
    if val="$(env_get "$key")"; then
      if [[ -z "${!key:-}" ]]; then
        printf -v "$key" '%s' "$val"
        export "$key"
      fi
    fi
  done
}

require_restic_env() {
  [[ -n "${RESTIC_REPOSITORY:-}" ]] || fail "RESTIC_REPOSITORY empty"
  [[ -n "${RESTIC_PASSWORD:-}" ]] || fail "RESTIC_PASSWORD empty"
  [[ -n "${AWS_ACCESS_KEY_ID:-}" ]] || fail "AWS_ACCESS_KEY_ID empty"
  [[ -n "${AWS_SECRET_ACCESS_KEY:-}" ]] || fail "AWS_SECRET_ACCESS_KEY empty"
  command -v restic >/dev/null 2>&1 || fail "restic not on PATH"
}

volume_name() {
  echo "${PROJECT}_$1"
}

untar_volume() {
  local short="$1"
  local archive="$2"
  local vol
  vol="$(volume_name "$short")"
  [[ -f "$archive" ]] || {
    echo "warn: missing $archive; skip $short" >&2
    return 0
  }
  echo "→ restore volume $vol from $(basename "$archive")"
  docker volume create "$vol" >/dev/null
  docker run --rm \
    -v "${vol}:/to" \
    -v "$(dirname "$archive"):/from:ro" \
    alpine:3.21 \
    sh -c "rm -rf /to/* /to/.[!.]* 2>/dev/null; tar xzf /from/$(basename "$archive") -C /to"
}

load_env
require_restic_env
export RESTIC_REPOSITORY RESTIC_PASSWORD
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-${OBJECT_STORAGE_REGION:-auto}}"

if (( DO_LIST == 1 )); then
  restic snapshots --tag stagea
  exit 0
fi

[[ -n "$SNAPSHOT" ]] || fail "snapshot id required (or --list). See --help."

if [[ "$PROJECT" == "stagea" ]]; then
  echo "WARNING: STAGEA_RESTORE_PROJECT=stagea will overwrite production volume names." >&2
  echo "Type OVERWRITE-PRODUCTION to continue:" >&2
  read -r prod_confirm
  [[ "$prod_confirm" == "OVERWRITE-PRODUCTION" ]] || fail "aborted"
fi

echo "About to restore snapshot ${SNAPSHOT} into Compose project '${PROJECT}'."
echo "Type the snapshot ID to confirm:"
read -r confirm
[[ "$confirm" == "$SNAPSHOT" ]] || fail "confirmation mismatch; aborted"

rm -rf "$STAGING"
mkdir -p "$STAGING"
chmod 700 "$STAGING"

echo "→ restic restore $SNAPSHOT"
restic restore "$SNAPSHOT" --target "$STAGING"

# restic backup of a directory may nest the staging path; find dumps/volumes.
DUMPS="$(find "$STAGING" -type d -name dumps | head -n 1 || true)"
VOLS="$(find "$STAGING" -type d -name volumes | head -n 1 || true)"
[[ -n "$DUMPS" && -n "$VOLS" ]] || fail "restored tree missing dumps/ or volumes/ under $STAGING"

untar_volume forum_data "${VOLS}/forum_data.tar.gz"
untar_volume forum_uploads "${VOLS}/forum_uploads.tar.gz"
untar_volume forum_redis_data "${VOLS}/forum_redis_data.tar.gz"
untar_volume wiki_images "${VOLS}/wiki_images.tar.gz"
untar_volume wiki_config "${VOLS}/wiki_config.tar.gz"
untar_volume caddy_data "${VOLS}/caddy_data.tar.gz"
untar_volume caddy_config "${VOLS}/caddy_config.tar.gz"
untar_volume blog_content "${VOLS}/blog_content.tar.gz"
untar_volume parts_uploads "${VOLS}/parts_uploads.tar.gz"
untar_volume parts_extensions "${VOLS}/parts_extensions.tar.gz"
# Prefer logical dumps for MariaDB, MySQL, and Postgres; data-dir tars are forensic only.
# Do not untar wiki_db_data, blog_db_data, auth_db_data, or parts_db_data over a live data dir.

COMPOSE=(docker compose -p "$PROJECT" -f "$COMPOSE_FILE" --env-file "$ENV_FILE")

echo "→ start wiki-db, blog-db, auth-db, parts-db (+ redis) in project $PROJECT for SQL import"
"${COMPOSE[@]}" up -d wiki-db blog-db auth-db parts-db forum-redis

echo "→ wait for wiki-db, blog-db, auth-db, parts-db healthy"
for _ in $(seq 1 90); do
  ready=0
  for svc in wiki-db blog-db auth-db parts-db; do
    cid="$("${COMPOSE[@]}" ps -q "$svc" 2>/dev/null || true)"
    st=""
    if [[ -n "$cid" ]]; then
      st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$cid" 2>/dev/null || true)"
    fi
    if [[ "$st" == "healthy" || "$st" == "running" ]]; then
      ready=$((ready + 1))
    fi
  done
  [[ "$ready" -eq 4 ]] && break
  sleep 2
done

wiki_db="$(grep -E '^WIKI_DB_NAME=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
wiki_user="$(grep -E '^WIKI_DB_USER=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
wiki_pass="$(grep -E '^WIKI_DB_PASSWORD=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
wiki_db="${wiki_db%\"}"
wiki_db="${wiki_db#\"}"
wiki_user="${wiki_user%\"}"
wiki_user="${wiki_user#\"}"
wiki_pass="${wiki_pass%\"}"
wiki_pass="${wiki_pass#\"}"

if [[ -f "${DUMPS}/wiki-mariadb.sql" ]]; then
  echo "→ import MariaDB dump"
  "${COMPOSE[@]}" exec -T wiki-db \
    mariadb -u"$wiki_user" -p"$wiki_pass" "$wiki_db" \
    <"${DUMPS}/wiki-mariadb.sql"
else
  echo "warn: no wiki-mariadb.sql in snapshot" >&2
fi

blog_db="$(grep -E '^BLOG_DB_NAME=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
blog_user="$(grep -E '^BLOG_DB_USER=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
blog_pass="$(grep -E '^BLOG_DB_PASSWORD=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
blog_db="${blog_db%\"}"
blog_db="${blog_db#\"}"
blog_user="${blog_user%\"}"
blog_user="${blog_user#\"}"
blog_pass="${blog_pass%\"}"
blog_pass="${blog_pass#\"}"

if [[ -f "${DUMPS}/blog-mysql.sql" ]]; then
  echo "→ import MySQL dump"
  "${COMPOSE[@]}" exec -T blog-db \
    mysql -u"$blog_user" -p"$blog_pass" "$blog_db" \
    <"${DUMPS}/blog-mysql.sql"
else
  echo "warn: no blog-mysql.sql in snapshot" >&2
fi

auth_db="$(grep -E '^AUTH_DB_NAME=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
auth_user="$(grep -E '^AUTH_DB_USER=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
auth_pass="$(grep -E '^AUTH_DB_PASSWORD=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
auth_db="${auth_db%\"}"; auth_db="${auth_db#\"}"
auth_user="${auth_user%\"}"; auth_user="${auth_user#\"}"
auth_pass="${auth_pass%\"}"; auth_pass="${auth_pass#\"}"

if [[ -f "${DUMPS}/auth-postgres.sql" ]]; then
  echo "→ import PostgreSQL dump (auth-db)"
  "${COMPOSE[@]}" exec -T -e PGPASSWORD="$auth_pass" auth-db \
    psql -v ON_ERROR_STOP=1 -U "$auth_user" -d "$auth_db" \
    <"${DUMPS}/auth-postgres.sql"
else
  echo "warn: no auth-postgres.sql in snapshot" >&2
fi

parts_db="$(grep -E '^PARTS_DB_NAME=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
parts_user="$(grep -E '^PARTS_DB_USER=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
parts_pass="$(grep -E '^PARTS_DB_PASSWORD=' "$ENV_FILE" | tail -n 1 | cut -d= -f2-)"
parts_db="${parts_db%\"}"; parts_db="${parts_db#\"}"
parts_user="${parts_user%\"}"; parts_user="${parts_user#\"}"
parts_pass="${parts_pass%\"}"; parts_pass="${parts_pass#\"}"

if [[ -f "${DUMPS}/parts-postgres.sql" ]]; then
  echo "→ import PostgreSQL dump (parts-db)"
  "${COMPOSE[@]}" exec -T -e PGPASSWORD="$parts_pass" parts-db \
    psql -v ON_ERROR_STOP=1 -U "$parts_user" -d "$parts_db" \
    <"${DUMPS}/parts-postgres.sql"
else
  echo "warn: no parts-postgres.sql in snapshot" >&2
fi

if [[ "${STAGEA_RESTORE_SKIP_CADDY:-0}" == "1" ]]; then
  echo "→ bring throwaway stack up (skipping Caddy; host 80/443 owned elsewhere)"
  "${COMPOSE[@]}" up -d --remove-orphans --scale caddy=0
else
  echo "→ bring full throwaway stack up"
  "${COMPOSE[@]}" up -d --remove-orphans
fi

END_TS="$(date +%s)"
ELAPSED=$((END_TS - START_TS))

cat <<EOF

restore ok
  project:   $PROJECT
  snapshot:  $SNAPSHOT
  elapsed:   ${ELAPSED}s (record this — it is your measured RTO sample)

Verify (production_plan §8):
  1. A known forum post is present on forum in this project
  2. A known wiki edit is present
  3. A known blog post is present (snapshots taken after slice 9)
  4. Keycloak \`stagea\` realm + clients exist (auth-postgres.sql)
  5. Directus admin/collections and uploads exist (parts-postgres.sql + parts_uploads)
  6. Compare elapsed seconds to the 2-hour RTO target

Tear down throwaway (does NOT use -v unless you add it — avoid -v on production):
  docker compose -p $PROJECT -f infra/compose.yaml --env-file infra/.env down
  (add --scale caddy=0 to the up command when STAGEA_RESTORE_SKIP_CADDY=1)

Staging left at: $STAGING (rm -rf when done)
EOF
exit 0
