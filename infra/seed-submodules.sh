#!/usr/bin/env bash
# Seed git submodules from pinned gitlink SHAs.
#
# Use on local/dev checkouts (or temporary build checkouts) where submodule
# content is needed for builds. Production hosts can stay submodule-free when
# they consume published images.
#
# Safety:
# - Never touches infra/.env, Docker volumes, or containers; git only.
# - Aborts before changing anything if any selected submodule has a dirty
#   working tree (tracked or untracked changes).
# - Checks out only the superproject's pinned gitlink SHA; never floats a branch.
#
# Usage: ./infra/seed-submodules.sh [--check] [--help] [PATH ...]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./infra/seed-submodules.sh [--check] [PATH ...]

  (default)  Initialize/update selected submodules (default: all) to the
             superproject's pinned gitlink SHAs.
  --check    Report readiness only; make no changes. Exit 1 if any selected
             submodule is uninitialized, dirty, or not at the pinned SHA.
  PATH       Optional submodule path(s), e.g. shop or forum wiki.

Aborts before mutating if any selected submodule has a dirty worktree.
Never touches .env, volumes, or containers.
EOF
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "$REPO_ROOT"

CHECK=0
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --check) CHECK=1 ;;
    --help|-h) usage; exit 0 ;;
    -*) echo "error: unknown option: $arg" >&2; usage >&2; exit 1 ;;
    *) SELECTED+=("$arg") ;;
  esac
done

fail() {
  echo "error: $*" >&2
  exit 1
}

mapfile -t ALL_PATHS < <(git config --file .gitmodules --get-regexp '^submodule\..*\.path$' | awk '{print $2}')
if (( ${#ALL_PATHS[@]} == 0 )); then
  fail "no submodules found in .gitmodules"
fi

if (( ${#SELECTED[@]} == 0 )); then
  SELECTED=("${ALL_PATHS[@]}")
fi

is_known_path() {
  local needle="$1" p
  for p in "${ALL_PATHS[@]}"; do
    [[ "$p" == "$needle" ]] && return 0
  done
  return 1
}

for p in "${SELECTED[@]}"; do
  is_known_path "$p" || fail "not a submodule path: $p (known: ${ALL_PATHS[*]})"
done

# Resolve expected gitlink SHA for every selected path first.
declare -A EXPECTED=()
for p in "${SELECTED[@]}"; do
  entry="$(git ls-tree HEAD -- "$p" || true)"
  read -r mode kind sha _rest <<<"$entry" || true
  if [[ "${mode:-}" != "160000" || "${kind:-}" != "commit" || -z "${sha:-}" ]]; then
    fail "no gitlink entry for $p in HEAD (expected mode 160000 commit)"
  fi
  EXPECTED["$p"]="$sha"
done

submodule_initialized() {
  local line
  line="$(git submodule status -- "$1" 2>/dev/null || true)"
  [[ -n "$line" && "${line:0:1}" != "-" ]]
}

submodule_ready() {
  local p="$1" expected="${EXPECTED[$1]}"
  local head dirty
  submodule_initialized "$p" || return 1
  head="$(git -C "$p" rev-parse HEAD 2>/dev/null || true)"
  [[ "$head" == "$expected" ]] || return 1
  dirty="$(git -C "$p" status --porcelain --untracked-files=normal 2>/dev/null || true)"
  [[ -z "$dirty" ]] || return 1
  return 0
}

# Preflight: never mutate if any selected submodule is dirty.
declare -A STATE=()
dirty_found=0
for p in "${SELECTED[@]}"; do
  expected="${EXPECTED[$p]}"
  if ! submodule_initialized "$p"; then
    STATE["$p"]="uninitialized:$expected"
    continue
  fi
  head="$(git -C "$p" rev-parse HEAD 2>/dev/null || true)"
  dirty="$(git -C "$p" status --porcelain --untracked-files=normal 2>/dev/null || true)"
  if [[ -n "$dirty" ]]; then
    STATE["$p"]="dirty:$head"
    dirty_found=1
  elif [[ "$head" == "$expected" ]]; then
    STATE["$p"]="ready:$head"
  else
    STATE["$p"]="mismatch:$head"
  fi
done

if (( CHECK == 1 )); then
  rc=0
  for p in "${SELECTED[@]}"; do
    case "${STATE[$p]}" in
      ready:*) printf '%-8s %-8s %s (pinned %s)\n' "$p" "ready" "${STATE[$p]#ready:}" "${EXPECTED[$p]}" ;;
      mismatch:*) printf '%-8s %-8s %s (pinned %s)\n' "$p" "mismatch" "${STATE[$p]#mismatch:}" "${EXPECTED[$p]}"; rc=1 ;;
      dirty:*) printf '%-8s %-8s %s (pinned %s)\n' "$p" "dirty" "${STATE[$p]#dirty:}" "${EXPECTED[$p]}"; rc=1 ;;
      uninitialized:*) printf '%-8s %-8s pinned %s\n' "$p" "missing" "${EXPECTED[$p]}"; rc=1 ;;
    esac
  done
  exit "$rc"
fi

if (( dirty_found == 1 )); then
  for p in "${SELECTED[@]}"; do
    case "${STATE[$p]}" in
      dirty:*) echo "dirty working tree: $p" >&2 ;;
    esac
  done
  fail "refusing to seed submodules while selected worktrees are dirty; commit/stash or clean them first. No changes made."
fi

for p in "${SELECTED[@]}"; do
  expected="${EXPECTED[$p]}"
  case "${STATE[$p]}" in
    ready:*)
      echo "ok      $p @ ${expected:0:12}"
      ;;
    uninitialized:*|mismatch:*)
      echo "seeding $p @ ${expected:0:12}"
      git submodule update --init --recursive -- "$p"
      head="$(git -C "$p" rev-parse HEAD 2>/dev/null || true)"
      if [[ "$head" != "$expected" ]]; then
        fail "$p ended at ${head:-unknown}, expected $expected"
      fi
      dirty="$(git -C "$p" status --porcelain --untracked-files=normal 2>/dev/null || true)"
      if [[ -n "$dirty" ]]; then
        fail "$p is dirty after seeding; unexpected local changes"
      fi
      echo "seeded  $p @ ${expected:0:12}"
      ;;
  esac
done

for p in "${SELECTED[@]}"; do
  submodule_ready "$p" || fail "verification failed for $p"
done
echo "submodules ready: ${SELECTED[*]}"
