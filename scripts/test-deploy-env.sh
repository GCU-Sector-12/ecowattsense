#!/usr/bin/env bash
# Tests for the settings sync in scripts/deploy.sh. Fake values only.
# Usage: bash scripts/test-deploy-env.sh
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=deploy.sh
source "$HERE/deploy.sh"
set +eu

TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT
PASSED=0
FAILED=0
MARKER="# ews-env v1"
GIT_ID=(-c user.name=test -c user.email=test@example.com -c commit.gpgsign=false)

pass() { PASSED=$((PASSED + 1)); echo "PASS $1"; }

fail() {
  FAILED=$((FAILED + 1))
  echo "FAIL $1"
  sed 's/^/    /' "$TEST_ROOT/last.log"
}

run_case() {
  if ( "$2" ) > "$TEST_ROOT/last.log" 2>&1; then pass "$1"; return 0; fi
  fail "$1"
}

new_workdir() {
  WORK="$(mktemp -d "$TEST_ROOT/case.XXXXXX")"
  cd "$WORK" || exit 1
  ENV_CHANGED=0
}

write_env() { printf '%s\n' "$@" > .env; }
write_input() { printf '%s\n' "$MARKER" "$@" > in.txt; }
run_sync() { sync_env < in.txt > out.txt 2>&1; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
need() { "$@" || { echo "check failed: $*"; return 1; }; }
same_text() { [ "$(cat "$1")" = "$2" ]; }
has_line() { grep -qxF -- "$2" "$1"; }
has_text() { grep -qF -- "$2" "$1"; }

case_append() {
  new_workdir
  write_env "# top" "OTHER=x"
  write_input "EWS_CLIENT_KEY=fake-key-123"
  run_sync
  need same_text .env $'# top\nOTHER=x\nEWS_CLIENT_KEY=fake-key-123' || return 1
  need has_text out.txt "env: updated EWS_CLIENT_KEY" || return 1
  need [ "$ENV_CHANGED" -eq 1 ]
}

case_replace_in_place() {
  new_workdir
  write_env "# top" "EWS_A=old" "OTHER=x" "EWS_B=2"
  write_input "EWS_A=new"
  run_sync
  need same_text .env $'# top\nEWS_A=new\nOTHER=x\nEWS_B=2'
}

case_collapse_duplicates() {
  new_workdir
  write_env "EWS_A=1" "OTHER=y" "EWS_A=2"
  write_input "EWS_A=3"
  run_sync
  need same_text .env $'EWS_A=3\nOTHER=y'
}

case_unchanged() {
  new_workdir
  write_env "EWS_A=same"
  write_input "EWS_A=same"
  run_sync
  need has_text out.txt "env: unchanged" || return 1
  need [ "$ENV_CHANGED" -eq 0 ] || return 1
  need [ ! -e .env.bak ]
}

case_foreign_key() {
  new_workdir
  write_env "OTHER=x"
  write_input "PATH=fake-path" "OTHER_KEY=1"
  run_sync
  need same_text .env "OTHER=x" || return 1
  need has_text out.txt "env: skipped line 2" || return 1
  need has_text out.txt "env: skipped line 3"
}

case_protected_key() {
  new_workdir
  write_env "ECOWATTSENSE_FRONT_PORT=9999"
  write_input "ECOWATTSENSE_FRONT_PORT=1234"
  run_sync
  need same_text .env "ECOWATTSENSE_FRONT_PORT=9999" || return 1
  need has_text out.txt "env: skipped protected ECOWATTSENSE_FRONT_PORT"
}

case_no_marker() {
  new_workdir
  write_env "EWS_A=old"
  printf '%s\n' "EWS_A=new" > in.txt
  run_sync
  need same_text .env "EWS_A=old" || return 1
  need has_text out.txt "env: stdin ignored (no marker)"
}

case_odd_value() {
  new_workdir
  write_env "EWS_A=old"
  write_input 'EWS_ADMIN_PASSWORD=ab=c d #e"f'
  run_sync
  need has_line .env 'EWS_ADMIN_PASSWORD=ab=c d #e"f'
}

case_empty_value() {
  new_workdir
  write_env "EWS_A=old"
  write_input "EWS_A="
  run_sync
  need same_text .env "EWS_A=old" || return 1
  need has_text out.txt "env: skipped empty EWS_A"
}

case_dry_run() {
  new_workdir
  write_env "EWS_A=old"
  cp .env before.txt
  write_input "EWS_A=new" "EWS_B=fake-b"
  DRY_RUN=1
  run_sync
  need cmp -s .env before.txt || return 1
  need [ ! -e .env.bak ] || return 1
  need [ "$ENV_CHANGED" -eq 0 ] || return 1
  need has_text out.txt "env: would update EWS_A EWS_B"
}

case_modes() {
  new_workdir
  write_env "EWS_A=old"
  chmod 644 .env
  write_input "EWS_A=new"
  run_sync
  need [ "$(mode_of .env)" = "600" ] || return 1
  need [ -f .env.bak ] || return 1
  need [ "$(mode_of .env.bak)" = "600" ] || return 1
  need has_line .env.bak "EWS_A=old"
}

case_no_secret_printed() {
  new_workdir
  write_env "EWS_A=old"
  write_input "EWS_ADMIN_PASSWORD=fake-secret-xyz-789" "PATH=fake-secret-pw-555" \
    "ECOWATTSENSE_UID=fake-secret-uid-1" "garbage fake-secret-bad-9" "EWS_EMPTY="
  run_sync
  need has_text out.txt "env: updated EWS_ADMIN_PASSWORD" || return 1
  for secret in fake-secret-xyz-789 fake-secret-pw-555 fake-secret-uid-1 fake-secret-bad-9; do
    need [ "$(grep -cF -- "$secret" out.txt)" -eq 0 ] || return 1
  done
}

make_origin_repo() {
  git init -q --bare origin.git
  git init -q work
  cd work || exit 1
  mkdir deploy
  printf '%s\n' "# file" "EWS_A=from-file" "EWS_B=file-only" > deploy/staging.env
  git add deploy/staging.env
  git "${GIT_ID[@]}" commit -q -m "add staging env"
  git remote add origin ../origin.git
  git push -q origin HEAD:refs/heads/dev
  git fetch -q origin
}

case_committed_file() {
  new_workdir
  make_origin_repo
  write_input "EWS_A=from-stdin"
  run_sync
  need has_line .env "EWS_A=from-stdin" || return 1
  need has_line .env "EWS_B=file-only" || return 1
  need [ "$(grep -cF from-file .env)" -eq 0 ] || return 1
  need [ ! -e .env.bak ]
}

case_server_added() {
  new_workdir
  git init -q
  git "${GIT_ID[@]}" commit -q --allow-empty -m first
  OLD="$(git rev-parse HEAD)"
  NEW="$OLD"
  MODE=auto
  ENV_CHANGED=1
  has_containers() { return 0; }
  ( choose_services; echo "$SERVICES" ) > out.txt 2>&1
  need same_text out.txt "server" || return 1
  SERVICES="front"; add_server_if_env_changed
  need [ "$SERVICES" = "front server" ] || return 1
  SERVICES="server"; add_server_if_env_changed
  need [ "$SERVICES" = "server" ] || return 1
  SERVICES=""; add_server_if_env_changed
  need [ -z "$SERVICES" ]
}

# Put a fake git, docker and curl first in PATH. The fake git logs its arguments to git.log, the fake docker to docker.log.
# Switches (environment): FAKE_HEAD = checked-out branch (empty means detached HEAD); FAKE_NO_ENV=1 makes "git cat-file" fail,
# like a branch without its settings file; FAKE_NEW=1 makes origin/BRANCH differ from HEAD; FAKE_DIFF = changed file names;
# FAKE_CONTAINERS=1 makes "docker compose ps -q" list a container.
make_fake_tools() {
  mkdir -p fakebin
  cat > fakebin/git <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$PWD_LOG/git.log"
new_sha() { [ "${FAKE_NEW:-0}" = "1" ] && { echo 2222222222222222222222222222222222222222; return; }; echo 1111111111111111111111111111111111111111; }
case "$1" in
  symbolic-ref) [ -n "${FAKE_HEAD:-}" ] || exit 1; echo "$FAKE_HEAD" ;;
  rev-parse) [ "$2" = "HEAD" ] && echo 1111111111111111111111111111111111111111 || new_sha ;;
  cat-file) [ "${FAKE_NO_ENV:-0}" = "1" ] && exit 1 ;;
  diff) printf '%s\n' ${FAKE_DIFF:-} ;;
esac
exit 0
FAKE
  cat > fakebin/docker <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$PWD_LOG/docker.log"
[ "$2" = "ps" ] && [ "${FAKE_CONTAINERS:-0}" = "1" ] && echo abc
exit 0
FAKE
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > fakebin/curl
  chmod +x fakebin/git fakebin/docker fakebin/curl
}

# Run the whole script in dry run with the fake tools. Output in out.txt, exit code in code.txt.
run_script_dry() {
  make_fake_tools
  : > git.log
  PWD_LOG="$PWD" PATH="$PWD/fakebin:$PATH" bash "$HERE/deploy.sh" --dry-run < /dev/null > out.txt 2>&1
  echo $? > code.txt
}

case_branch_default_dev() {
  new_workdir
  unset ECOWATTSENSE_DEPLOY_BRANCH
  FAKE_HEAD=dev run_script_dry
  need same_text code.txt "0" || return 1
  need has_line git.log "fetch origin dev" || return 1
  need has_line git.log "rev-parse origin/dev" || return 1
  need has_line git.log "show origin/dev:deploy/staging.env" || return 1
  need [ "$(grep -c 'origin/main\|production.env' git.log)" -eq 0 ]
}

case_branch_other_used() {
  new_workdir
  FAKE_HEAD=main ECOWATTSENSE_DEPLOY_BRANCH=main run_script_dry
  need same_text code.txt "0" || return 1
  need has_line git.log "fetch origin main" || return 1
  need has_line git.log "rev-parse origin/main" || return 1
  need has_line git.log "show origin/main:deploy/production.env" || return 1
  need [ "$(grep -c 'origin/dev' git.log)" -eq 0 ]
}

# One bad name: the script exits with 2, prints the refusal and runs no git command at all.
refuse_one_branch() {
  ECOWATTSENSE_DEPLOY_BRANCH="$1" run_script_dry
  need same_text code.txt "2" || return 1
  need has_text out.txt "Refused ECOWATTSENSE_DEPLOY_BRANCH" || return 1
  need [ ! -s git.log ]
}

case_branch_bad_refused() {
  new_workdir
  refuse_one_branch "main;ls" || return 1
  refuse_one_branch "a b" || return 1
  refuse_one_branch '$(x)' || return 1
  refuse_one_branch "-x" || return 1
  refuse_one_branch "dev|x"
}

case_env_path_choice() {
  new_workdir
  BRANCH=dev
  need same_text <(branch_env_path) "deploy/staging.env" || return 1
  BRANCH=main
  need same_text <(branch_env_path) "deploy/production.env" || return 1
  BRANCH=release-1
  need same_text <(branch_env_path) "deploy/production.env"
}

case_env_file_missing_says_so() {
  new_workdir
  make_fake_tools
  : > git.log
  BRANCH=main
  PWD_LOG="$PWD" PATH="$PWD/fakebin:$PATH" FAKE_NO_ENV=1 read_committed_settings > out.txt 2>&1
  need has_text out.txt "env: no deploy/production.env on branch main, nothing read" || return 1
  need [ "$(grep -c '^show' git.log)" -eq 0 ]
}

case_production_file_read() {
  new_workdir
  make_origin_repo
  printf '%s\n' "EWS_A=from-production" > deploy/production.env
  git add deploy/production.env
  git "${GIT_ID[@]}" commit -q -m "add production env"
  git "${GIT_ID[@]}" send-pack ../origin.git HEAD:refs/heads/main > /dev/null 2>&1
  git fetch -q origin
  BRANCH=main
  write_input "EWS_C=stdin-c"
  run_sync
  need has_line .env "EWS_A=from-production" || return 1
  need [ "$(grep -cF file-only .env)" -eq 0 ] || return 1
  BRANCH=dev
  rm -f .env
  write_input "EWS_C=stdin-c"
  run_sync
  need has_line .env "EWS_B=file-only"
}

# Copy deploy.sh into a throw-away repo folder, so the script finds its repo root there and never touches the real .env.
# Runs it with the fake tools. Arguments go to the script, stdin comes from in.txt (empty when missing).
# Output in out.txt, exit code in code.txt, git and docker calls in git.log and docker.log.
run_fixture() {
  make_fake_tools
  mkdir -p repo/scripts
  cp "$HERE/deploy.sh" repo/scripts/deploy.sh
  [ -f in.txt ] || : > in.txt
  : > git.log
  : > docker.log
  ( cd repo && PWD_LOG="$OLDPWD" PATH="$OLDPWD/fakebin:$PATH" bash scripts/deploy.sh "$@" < ../in.txt > ../out.txt 2>&1 )
  echo $? > code.txt
}

# Refused branch check: exit 2, both names on stderr, .env unchanged, no git command except symbolic-ref.
refuse_checkout() {
  : > in.txt
  printf '%s\n' "EWS_A=old" > repo/.env
  cp repo/.env before.txt
  run_fixture "$@"
  need same_text code.txt "2" || return 1
  need has_text out.txt "checked out" || return 1
  need cmp -s repo/.env before.txt || return 1
  need [ ! -e repo/.env.bak ] || return 1
  need [ "$(grep -vc '^symbolic-ref' git.log)" -eq 0 ]
}

case_checkout_main_no_variable() {
  new_workdir
  mkdir repo
  unset ECOWATTSENSE_DEPLOY_BRANCH
  FAKE_HEAD=main refuse_checkout || return 1
  need has_text out.txt "'main'" || return 1
  need has_text out.txt "'dev'" || return 1
  FAKE_HEAD=main refuse_checkout --dry-run
}

case_checkout_dev_variable_main() {
  new_workdir
  mkdir repo
  ECOWATTSENSE_DEPLOY_BRANCH=main FAKE_HEAD=dev refuse_checkout || return 1
  ECOWATTSENSE_DEPLOY_BRANCH=main FAKE_HEAD=dev refuse_checkout --dry-run
}

case_checkout_detached() {
  new_workdir
  mkdir repo
  unset ECOWATTSENSE_DEPLOY_BRANCH
  FAKE_HEAD="" refuse_checkout || return 1
  need has_text out.txt "detached HEAD" || return 1
  FAKE_HEAD="" refuse_checkout --dry-run
}

# Matching checkout: the check passes and the script goes on to fetch the branch.
pass_checkout() {
  run_fixture "$@"
  need same_text code.txt "0" || return 1
  need has_line git.log "fetch origin $BRANCH_UNDER_TEST"
}

case_checkout_matches() {
  new_workdir
  BRANCH_UNDER_TEST=dev
  unset ECOWATTSENSE_DEPLOY_BRANCH
  FAKE_HEAD=dev pass_checkout || return 1
  FAKE_HEAD=dev pass_checkout --dry-run || return 1
  BRANCH_UNDER_TEST=main
  ECOWATTSENSE_DEPLOY_BRANCH=main FAKE_HEAD=main pass_checkout || return 1
  ECOWATTSENSE_DEPLOY_BRANCH=main FAKE_HEAD=main pass_checkout --dry-run
}

# Services fixture: a running stack and an .env with one data-source key and one other key.
services_fixture() {
  new_workdir
  mkdir repo
  printf '%s\n' "ECOWATTSENSE_DEVICES_DATA_SOURCE=mock" "ECOWATTSENSE_DASHBOARD_DATA_SOURCE=database" > repo/.env
  cp repo/.env before.txt
  unset ECOWATTSENSE_DEPLOY_BRANCH
  export FAKE_HEAD=dev FAKE_CONTAINERS=1
  unset FAKE_NEW FAKE_DIFF
}

# Dry run first: it must say $1 and leave .env alone. Then the real run on the same state must build $1.
# $2.. are script arguments (the mode).
expect_services() {
  local want="$1"
  shift
  run_fixture "$@" --dry-run
  need has_text out.txt "dry run: would build $want (" || return 1
  need cmp -s repo/.env before.txt || return 1
  need [ ! -e repo/.env.bak ] || return 1
  need [ "$(grep -c '^merge' git.log)" -eq 0 ] || return 1
  run_fixture "$@"
  need has_line docker.log "compose up -d --build $want"
}

case_front_data_key_only() {
  services_fixture
  write_input "ECOWATTSENSE_DEVICES_DATA_SOURCE=real"
  expect_services "server front"
}

case_server_other_key_only() {
  services_fixture
  write_input "ECOWATTSENSE_DASHBOARD_DATA_SOURCE=mock"
  expect_services "server"
}

case_front_listed_once() {
  services_fixture
  export FAKE_NEW=1 FAKE_DIFF="dashboard/src/app.js"
  write_input "ECOWATTSENSE_DEVICES_DATA_SOURCE=real"
  expect_services "front server" || return 1
  need [ "$(grep -o 'front' docker.log | wc -l)" -eq 1 ]
}

case_mode_server_data_key() {
  services_fixture
  write_input "ECOWATTSENSE_DEVICES_DATA_SOURCE=real"
  expect_services "server front" server
}

case_nothing_new_both() {
  services_fixture
  write_input "ECOWATTSENSE_DEVICES_DATA_SOURCE=mock"
  run_fixture --dry-run
  need has_text out.txt "nothing new" || return 1
  run_fixture
  need has_text out.txt "nothing new" || return 1
  need [ "$(grep -c 'compose up' docker.log)" -eq 0 ]
}

case_first_run_no_env() {
  services_fixture
  rm -f repo/.env
  export FAKE_CONTAINERS=0
  write_input "ECOWATTSENSE_DEVICES_DATA_SOURCE=real"
  run_fixture --dry-run
  need has_text out.txt "dry run: would build all (" || return 1
  need [ ! -e repo/.env ] || return 1
  run_fixture
  need has_line docker.log "compose up -d --build" || return 1
  need has_line repo/.env "ECOWATTSENSE_DEVICES_DATA_SOURCE=real"
}

# The front build arguments of docker-compose.yml and FRONT_BUILD_KEYS must name the same keys.
case_front_keys_match_compose() {
  new_workdir
  grep 'VITE_.*: \${ECOWATTSENSE_' "$HERE/../docker-compose.yml" | grep -o 'ECOWATTSENSE_[A-Z0-9_]*' | sort > compose-keys.txt
  need [ -s compose-keys.txt ] || return 1
  printf '%s\n' ${FRONT_BUILD_KEYS:-} | sort > script-keys.txt
  need [ -s script-keys.txt ] || return 1
  need cmp -s compose-keys.txt script-keys.txt
}

run_case "1 new key is appended" case_append
run_case "2 changed value replaced in place" case_replace_in_place
run_case "3 duplicate keys collapse" case_collapse_duplicates
run_case "4 same value is unchanged" case_unchanged
run_case "5 foreign key is skipped" case_foreign_key
run_case "6 protected key is skipped" case_protected_key
run_case "7 stdin without marker is ignored" case_no_marker
run_case "8 odd value stored exactly" case_odd_value
run_case "9 empty value is skipped" case_empty_value
run_case "10 dry run writes nothing" case_dry_run
run_case "11 file modes are 600" case_modes
run_case "12 no secret value is printed" case_no_secret_printed
run_case "13 committed file, stdin wins" case_committed_file
run_case "14 env change adds server, no exit" case_server_added
run_case "15 default branch is dev" case_branch_default_dev
run_case "16 another branch is used" case_branch_other_used
run_case "17 bad branch refused, nothing fetched" case_branch_bad_refused
run_case "18 settings file by branch" case_env_path_choice
run_case "19 missing production file says so" case_env_file_missing_says_so
run_case "20 production file read on main" case_production_file_read
run_case "21 main checked out, no variable: refused" case_checkout_main_no_variable
run_case "22 dev checked out, variable main: refused" case_checkout_dev_variable_main
run_case "23 detached HEAD refused" case_checkout_detached
run_case "24 matching checkout passes" case_checkout_matches
run_case "25 data-source key rebuilds front" case_front_data_key_only
run_case "26 other key rebuilds server only" case_server_other_key_only
run_case "27 front listed once with code change" case_front_listed_once
run_case "28 mode server with data-source key" case_mode_server_data_key
run_case "29 nothing new in both runs" case_nothing_new_both
run_case "30 first run without .env" case_first_run_no_env
run_case "31 front keys match docker-compose.yml" case_front_keys_match_compose

echo "Passed: $PASSED, failed: $FAILED"
[ "$FAILED" -eq 0 ]
