#!/usr/bin/env bash
#
# deploy.sh - deploy a Laravel app on cPanel shared hosting.
#
# Run it on the server, over SSH or from cPanel's Terminal (or as a
# .cpanel.yml deployment task). It pulls the latest code, installs Composer
# dependencies, optionally migrates, rebuilds Laravel's caches, restarts
# queue workers and, for "layout A", copies public/ into public_html.
#
# Copyright (c) 2026 Muhammad Asim Saleem
# Released under the MIT License. See LICENSE for details.

set -Eeuo pipefail

VERSION="1.0.2"
PROG="deploy.sh"

EXIT_OK=0
EXIT_FAILED=1   # a deploy step failed
EXIT_USAGE=2    # bad command line / invalid setting
EXIT_CONFIG=3   # config missing or wrong, preflight failed
EXIT_LOCKED=4   # another deploy is running

# ---------------------------------------------------------------------------
# Defaults (overridden by deploy.conf, then by flags)
# ---------------------------------------------------------------------------
APP_DIR=""
PUBLIC_HTML=""
GIT_PULL="yes"
GIT_REMOTE="origin"
GIT_BRANCH="main"
GIT_RESET="no"
PHP_BIN="php"
COMPOSER_CMD=""
COMPOSER_INSTALL="yes"
COMPOSER_FLAGS="--no-dev --optimize-autoloader --no-interaction --prefer-dist"
MAINTENANCE="yes"
MAINTENANCE_SECRET=""
MAINTENANCE_RETRY="60"
UP_ON_FAILURE="no"
MIGRATE="no"
CACHE="yes"
CACHE_COMMANDS="config:cache route:cache view:cache event:cache"
QUEUE_RESTART="yes"
SYNC_METHOD="auto"
SYNC_DELETE="no"
PUBLIC_SYNC_EXCLUDE="index.php .htaccess storage hot .user.ini php.ini .well-known cgi-bin error_log"
LOG_FILE=""

CONFIG_KEYS="APP_DIR PUBLIC_HTML GIT_PULL GIT_REMOTE GIT_BRANCH GIT_RESET PHP_BIN
COMPOSER_CMD COMPOSER_INSTALL COMPOSER_FLAGS MAINTENANCE MAINTENANCE_SECRET
MAINTENANCE_RETRY UP_ON_FAILURE MIGRATE CACHE CACHE_COMMANDS QUEUE_RESTART
SYNC_METHOD SYNC_DELETE PUBLIC_SYNC_EXCLUDE LOG_FILE"

# Runtime state
DRY_RUN=0
CONFIG_FILE=""
LOCK_DIR=""
LOCK_HELD=0
IS_DOWN=0
CURRENT_STEP=""
COMPOSER=()
EXCLUDES=()
CACHE_CMDS=()
declare -A CLI=()

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
log_line() {
    if [[ -n "$LOG_FILE" && $DRY_RUN -eq 0 ]]; then
        printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOG_FILE" 2>/dev/null || true
    fi
}
say() { printf '%s\n' "$*"; log_line "$*"; }
step() { CURRENT_STEP=$1; say "==> $1"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; log_line "WARNING: $*"; }
die() {
    local code=$1
    shift
    printf 'ERROR: %s\n' "$*" >&2
    log_line "ERROR: $*"
    exit "$code"
}

# Render a command for display, hiding secrets.
show_cmd() {
    local out="" arg
    for arg in "$@"; do
        case "$arg" in
            --secret=*) arg="--secret=********" ;;
        esac
        if [[ "$arg" =~ [[:space:]] ]]; then arg="'$arg'"; fi
        out+="${out:+ }$arg"
    done
    printf '%s\n' "$out"
}

# run CMD... : print, then execute unless --dry-run.
run() {
    if [[ $DRY_RUN -eq 1 ]]; then
        say "    [dry-run] \$ $(show_cmd "$@")"
        return 0
    fi
    say "    \$ $(show_cmd "$@")"
    "$@"
}

artisan() { run "$PHP_BIN" artisan "$@"; }

usage() {
    cat <<EOF
$PROG $VERSION - deploy a Laravel app on cPanel shared hosting

Usage: $PROG [options]

Options:
  -c, --config FILE     Config file (KEY=VALUE). Default search order:
                        \$DEPLOY_CONFIG, ./deploy.conf, deploy.conf next to
                        this script, ~/.config/laravel-cpanel-deploy/deploy.conf
  -n, --dry-run         Print the deploy plan; change nothing
  -b, --branch NAME     Git branch to deploy (default: main)
      --migrate         Run "php artisan migrate --force"
      --no-migrate      Do not migrate (default)
      --no-pull         Skip git (code already updated, e.g. by .cpanel.yml)
      --no-composer     Skip composer install (vendor/ uploaded manually)
      --no-maintenance  Do not put the site in maintenance mode
      --no-cache        Do not rebuild config/route/view/event caches
      --no-queue-restart  Do not signal queue workers to restart
      --no-sync         Do not copy public/ into public_html (layout A)
  -h, --help            Show this help
  -V, --version         Show version

Exit codes: 0 ok, 1 a step failed, 2 usage, 3 config/preflight, 4 locked
EOF
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
is_yes() {
    case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
        1 | y | yes | true | on) return 0 ;;
        *) return 1 ;;
    esac
}

# A yes/no setting must be a recognised value: a typo such as MIGRATE=yse
# must stop the deploy instead of silently meaning "no".
is_yes_no() {
    case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
        "" | 1 | y | yes | true | on | 0 | n | no | false | off) return 0 ;;
        *) return 1 ;;
    esac
}

expand_home() {
    local v=$1
    # The quoted "~" is deliberate: it matches a literal tilde in a config
    # value, which this function then expands itself.
    # shellcheck disable=SC2088
    case "$v" in
        "~") v=$HOME ;;
        "~/"*) v="$HOME/${v#"~/"}" ;;
    esac
    v=${v//\$\{HOME\}/$HOME}
    v=${v//\$HOME/$HOME}
    printf '%s\n' "$v"
}

# Config: KEY=VALUE lines. Parsed, never sourced, so it cannot run code.
load_config() {
    local file=$1 line key value lineno=0
    # A quoted value, optionally followed by a comment: "main" # production
    local double_quoted='^"([^"]*)"([[:space:]]+#.*)?$'
    local single_quoted="^'([^']*)'([[:space:]]+#.*)?\$"
    [[ -r "$file" ]] || die "$EXIT_CONFIG" "Cannot read config file: $file"
    while IFS= read -r line || [[ -n "$line" ]]; do
        lineno=$((lineno + 1))
        line=${line%$'\r'}
        line=${line#"${line%%[![:space:]]*}"}
        [[ -z "$line" || "$line" == \#* ]] && continue
        line=${line#export }
        if [[ ! "$line" =~ ^([A-Z_][A-Z0-9_]*)=(.*)$ ]]; then
            warn "Ignoring malformed line $lineno in $file"
            continue
        fi
        key=${BASH_REMATCH[1]}
        value=${BASH_REMATCH[2]}
        value=${value%"${value##*[![:space:]]}"}
        if [[ "$value" =~ $double_quoted || "$value" =~ $single_quoted ]]; then
            value=${BASH_REMATCH[1]}
        elif [[ "$value" =~ ^\"(.*)\"$ || "$value" =~ ^\'(.*)\'$ ]]; then
            value=${BASH_REMATCH[1]}
        else
            value=${value%%[[:space:]]#*}
            value=${value%"${value##*[![:space:]]}"}
        fi
        if [[ " ${CONFIG_KEYS//$'\n'/ } " != *" $key "* ]]; then
            warn "Unknown setting '$key' on line $lineno of $file (ignored)"
            continue
        fi
        case "$key" in
            APP_DIR | PUBLIC_HTML | PHP_BIN | LOG_FILE) value=$(expand_home "$value") ;;
        esac
        printf -v "$key" '%s' "$value"
    done <"$file"
}

find_config() {
    local script_dir
    script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
    local candidate
    for candidate in "${CONFIG_FILE}" "${DEPLOY_CONFIG:-}" "$PWD/deploy.conf" \
        "$script_dir/deploy.conf" "$HOME/.config/laravel-cpanel-deploy/deploy.conf"; do
        if [[ -n "$candidate" && ( -f "$candidate" || "$candidate" == "$CONFIG_FILE" ) ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

need_arg() {
    if [[ $# -lt 2 || -z "$2" ]]; then
        printf '%s: option %s requires a value\n' "$PROG" "$1" >&2
        exit "$EXIT_USAGE"
    fi
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -c | --config) need_arg "$@"; CONFIG_FILE=$2; shift 2 ;;
            --config=*) CONFIG_FILE=${1#*=}; shift ;;
            -n | --dry-run) DRY_RUN=1; shift ;;
            -b | --branch) need_arg "$@"; CLI[GIT_BRANCH]=$2; shift 2 ;;
            --branch=*) CLI[GIT_BRANCH]=${1#*=}; shift ;;
            --migrate) CLI[MIGRATE]=yes; shift ;;
            --no-migrate) CLI[MIGRATE]=no; shift ;;
            --no-pull) CLI[GIT_PULL]=no; shift ;;
            --no-composer) CLI[COMPOSER_INSTALL]=no; shift ;;
            --no-maintenance) CLI[MAINTENANCE]=no; shift ;;
            --no-cache) CLI[CACHE]=no; shift ;;
            --no-queue-restart) CLI[QUEUE_RESTART]=no; shift ;;
            --no-sync) CLI[SYNC]=no; shift ;;
            -h | --help) usage; exit "$EXIT_OK" ;;
            -V | --version) printf '%s %s\n' "$PROG" "$VERSION"; exit "$EXIT_OK" ;;
            *)
                printf '%s: unknown argument: %s\nTry --help.\n' "$PROG" "$1" >&2
                exit "$EXIT_USAGE"
                ;;
        esac
    done
}

apply_cli() {
    local key
    [[ ${#CLI[@]} -gt 0 ]] || return 0
    for key in "${!CLI[@]}"; do
        if [[ "$key" == "SYNC" ]]; then
            continue
        fi
        printf -v "$key" '%s' "${CLI[$key]}"
    done
}

invalid() {
    printf '%s: invalid setting: %s\n' "$PROG" "$*" >&2
    exit "$EXIT_USAGE"
}

validate() {
    [[ -n "$APP_DIR" ]] || die "$EXIT_CONFIG" "APP_DIR is not set (copy deploy.conf.example to deploy.conf and edit it)"
    [[ "$APP_DIR" != "/" ]] || invalid "APP_DIR must not be /"
    [[ "$PUBLIC_HTML" != "/" ]] || invalid "PUBLIC_HTML must not be /"
    APP_DIR=${APP_DIR%/}
    PUBLIC_HTML=${PUBLIC_HTML%/}
    [[ "$APP_DIR" == /* ]] || invalid "APP_DIR must be an absolute path (got '$APP_DIR')"
    if [[ -n "$PUBLIC_HTML" ]]; then
        [[ "$PUBLIC_HTML" == /* ]] || invalid "PUBLIC_HTML must be an absolute path"
        [[ "$PUBLIC_HTML" != "$APP_DIR/public" ]] ||
            invalid "PUBLIC_HTML equals APP_DIR/public; that is layout B, leave PUBLIC_HTML empty"
        [[ "$PUBLIC_HTML" != "$APP_DIR" && "$PUBLIC_HTML" != "${HOME%/}" ]] ||
            invalid "PUBLIC_HTML must be a dedicated web root, not '$PUBLIC_HTML'"
        case "$APP_DIR/" in
            "$PUBLIC_HTML"/*) invalid "APP_DIR is inside PUBLIC_HTML; the app code would be web-accessible" ;;
        esac
    fi
    [[ "$GIT_BRANCH" =~ ^[A-Za-z0-9._/-]+$ && "$GIT_BRANCH" != -* ]] || invalid "GIT_BRANCH '$GIT_BRANCH'"
    [[ "$GIT_REMOTE" =~ ^[A-Za-z0-9._-]+$ && "$GIT_REMOTE" != -* ]] || invalid "GIT_REMOTE '$GIT_REMOTE'"
    [[ "$MAINTENANCE_RETRY" =~ ^[0-9]+$ ]] || invalid "MAINTENANCE_RETRY must be a number of seconds"
    case "$SYNC_METHOD" in auto | rsync | cp) ;; *) invalid "SYNC_METHOD must be auto, rsync or cp" ;; esac
    local flag
    for flag in GIT_PULL GIT_RESET COMPOSER_INSTALL MAINTENANCE UP_ON_FAILURE MIGRATE CACHE QUEUE_RESTART SYNC_DELETE; do
        is_yes_no "${!flag}" || invalid "$flag must be yes or no (got '${!flag}')"
    done
    # Split list settings once, without glob expansion.
    read -r -a EXCLUDES <<<"$PUBLIC_SYNC_EXCLUDE"
    read -r -a CACHE_CMDS <<<"$CACHE_COMMANDS"
    local e
    for e in ${EXCLUDES[@]+"${EXCLUDES[@]}"}; do
        [[ "$e" != */* ]] || invalid "PUBLIC_SYNC_EXCLUDE entries are top-level names, '$e' contains a slash"
    done
    local c
    for c in ${CACHE_CMDS[@]+"${CACHE_CMDS[@]}"}; do
        [[ "$c" =~ ^[a-z][a-z0-9:-]*$ ]] || invalid "CACHE_COMMANDS entry '$c' is not an artisan command name"
    done
    if [[ -n "$MAINTENANCE_SECRET" && ! "$MAINTENANCE_SECRET" =~ ^[A-Za-z0-9_-]+$ ]]; then
        invalid "MAINTENANCE_SECRET may only contain letters, digits, '-' and '_'"
    fi
    if [[ -n "$LOG_FILE" ]]; then LOG_FILE=$(expand_home "$LOG_FILE"); fi
}

# Problems are fatal on a real run but only warnings in --dry-run, so the
# plan can be previewed from anywhere.
problem() {
    if [[ $DRY_RUN -eq 1 ]]; then
        warn "$* (would stop a real deploy)"
    else
        die "$EXIT_CONFIG" "$*"
    fi
}

resolve_composer() {
    COMPOSER=()
    if [[ -n "$COMPOSER_CMD" ]]; then
        read -r -a COMPOSER <<<"$COMPOSER_CMD"
        return 0
    fi
    # A composer.phar you placed yourself wins: it runs with PHP_BIN, which
    # avoids the "wrong PHP version" problem of a global composer wrapper.
    local phar
    for phar in "$APP_DIR/composer.phar" "$HOME/composer.phar" "$HOME/bin/composer.phar"; do
        if [[ -f "$phar" ]]; then
            COMPOSER=("$PHP_BIN" "$phar")
            return 0
        fi
    done
    if command -v composer >/dev/null 2>&1; then
        COMPOSER=(composer)
        return 0
    fi
    return 1
}

# The checkout must be on the deploy branch and clean. This is checked before
# maintenance mode, so a deploy that cannot start never takes the site down.
check_checkout() {
    local current
    current=$(git -C "$APP_DIR" symbolic-ref --short -q HEAD || true)
    if [[ "$current" != "$GIT_BRANCH" ]]; then
        problem "Checked-out branch is '${current:-none (detached HEAD)}', expected '$GIT_BRANCH'. Run: git checkout $GIT_BRANCH"
    fi
    if ! is_yes "$GIT_RESET" && [[ -n "$(git -C "$APP_DIR" status --porcelain --untracked-files=no)" ]]; then
        problem "Tracked files were modified on the server. Commit/discard them or set GIT_RESET=yes"
    fi
}

preflight() {
    step "Preflight checks"
    if [[ ! -d "$APP_DIR" ]]; then
        problem "APP_DIR does not exist: $APP_DIR"
    elif [[ ! -f "$APP_DIR/artisan" ]]; then
        problem "No artisan file in $APP_DIR; is APP_DIR the Laravel project root?"
    fi
    if [[ -d "$APP_DIR" && ! -f "$APP_DIR/.env" ]]; then
        problem "$APP_DIR/.env is missing (copy .env.example, fill it in, run php artisan key:generate)"
    fi

    local php_version=""
    if php_version=$("$PHP_BIN" -r 'echo PHP_VERSION;' 2>/dev/null); then
        say "    PHP $php_version ($PHP_BIN)"
    else
        problem "PHP binary not runnable: $PHP_BIN (set PHP_BIN in the config)"
    fi

    if is_yes "$GIT_PULL"; then
        if ! command -v git >/dev/null 2>&1; then
            problem "git not found; use --no-pull or install code another way"
        elif [[ -d "$APP_DIR" ]] && ! git -C "$APP_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            problem "$APP_DIR is not a git checkout (use --no-pull, or clone the repository there)"
        elif [[ -d "$APP_DIR" ]]; then
            check_checkout
        fi
    fi

    if is_yes "$COMPOSER_INSTALL"; then
        if resolve_composer; then
            say "    Composer: $(show_cmd "${COMPOSER[@]}")"
        else
            COMPOSER=(composer)
            problem "Composer not found. Put composer.phar in $APP_DIR or \$HOME, set COMPOSER_CMD, or use --no-composer"
        fi
    fi

    if [[ -n "$PUBLIC_HTML" ]]; then
        say "    Layout A: public/ is copied into $PUBLIC_HTML"
        if [[ ! -d "$PUBLIC_HTML" ]]; then
            problem "PUBLIC_HTML does not exist: $PUBLIC_HTML"
        elif [[ ! -f "$PUBLIC_HTML/index.php" ]]; then
            warn "$PUBLIC_HTML/index.php is missing; install templates/index.php there (it is never overwritten)"
        elif ! grep -q 'bootstrap/app.php' "$PUBLIC_HTML/index.php"; then
            warn "$PUBLIC_HTML/index.php does not look like a Laravel front controller"
        fi
        if [[ "$SYNC_METHOD" == "rsync" && "${CLI[SYNC]:-}" != "no" ]] && ! command -v rsync >/dev/null 2>&1; then
            problem "SYNC_METHOD=rsync but rsync is not installed (use SYNC_METHOD=auto or cp)"
        fi
    else
        say "    Layout B: the document root points at $APP_DIR/public (no copy needed)"
    fi
}

acquire_lock() {
    [[ $DRY_RUN -eq 0 ]] || return 0
    mkdir -p "$APP_DIR/storage/framework"
    LOCK_DIR="$APP_DIR/storage/framework/deploy.lock"
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" >"$LOCK_DIR/pid"
        LOCK_HELD=1
        return 0
    fi
    local pid
    pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        die "$EXIT_LOCKED" "Another deploy is running (pid $pid). Lock: $LOCK_DIR"
    fi
    warn "Removing stale deploy lock (pid ${pid:-unknown} is not running)"
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" || die "$EXIT_LOCKED" "Could not create lock $LOCK_DIR"
    printf '%s\n' "$$" >"$LOCK_DIR/pid"
    LOCK_HELD=1
}

# ---------------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------------
step_prepare_dirs() {
    step "Ensuring storage and bootstrap/cache directories exist"
    run mkdir -p storage/app/public storage/framework/cache/data storage/framework/sessions \
        storage/framework/views storage/logs bootstrap/cache
}

step_maintenance_down() {
    is_yes "$MAINTENANCE" || return 0
    step "Entering maintenance mode"
    if [[ $DRY_RUN -eq 0 && ! -f vendor/autoload.php ]]; then
        warn "vendor/ is not installed yet (first deploy?); skipping maintenance mode"
        return 0
    fi
    local -a args=(down "--retry=$MAINTENANCE_RETRY")
    if [[ -n "$MAINTENANCE_SECRET" ]]; then
        args+=("--secret=$MAINTENANCE_SECRET")
        say "    (bypass URL: APP_URL/<MAINTENANCE_SECRET>; value hidden)"
    fi
    artisan "${args[@]}"
    IS_DOWN=1
}

step_git() {
    is_yes "$GIT_PULL" || return 0
    step "Updating code from $GIT_REMOTE/$GIT_BRANCH"
    if [[ $DRY_RUN -eq 0 ]]; then
        git rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
            die "$EXIT_CONFIG" "$APP_DIR is not a git checkout (use --no-pull)"
        say "    before: $(git rev-parse --short HEAD)"
    fi
    run git fetch --prune "$GIT_REMOTE" "$GIT_BRANCH"
    if is_yes "$GIT_RESET"; then
        run git reset --hard "$GIT_REMOTE/$GIT_BRANCH"
    else
        run git merge --ff-only "$GIT_REMOTE/$GIT_BRANCH"
    fi
    if [[ $DRY_RUN -eq 0 ]]; then
        say "    after:  $(git rev-parse --short HEAD) $(git log -1 --format=%s)"
    fi
}

step_composer() {
    is_yes "$COMPOSER_INSTALL" || return 0
    step "Installing Composer dependencies"
    local -a flags=()
    read -r -a flags <<<"$COMPOSER_FLAGS"
    run "${COMPOSER[@]}" install ${flags[@]+"${flags[@]}"}
}

step_migrate() {
    is_yes "$MIGRATE" || return 0
    step "Running database migrations"
    artisan migrate --force
}

step_cache() {
    is_yes "$CACHE" || return 0
    step "Rebuilding Laravel caches"
    local c
    for c in ${CACHE_CMDS[@]+"${CACHE_CMDS[@]}"}; do
        artisan "$c"
    done
}

step_queue_restart() {
    is_yes "$QUEUE_RESTART" || return 0
    step "Signalling queue workers to restart"
    artisan queue:restart
}

is_excluded() {
    local name=$1 e
    for e in ${EXCLUDES[@]+"${EXCLUDES[@]}"}; do
        [[ "$name" == "$e" ]] && return 0
    done
    return 1
}

step_sync_public() {
    [[ -n "$PUBLIC_HTML" ]] || return 0
    if [[ "${CLI[SYNC]:-}" == "no" ]]; then return 0; fi
    local src="$APP_DIR/public" dst="$PUBLIC_HTML" method=$SYNC_METHOD
    if [[ "$method" == "auto" ]]; then
        if command -v rsync >/dev/null 2>&1; then method="rsync"; else method="cp"; fi
    fi
    step "Copying public/ into $dst ($method)"
    if [[ $DRY_RUN -eq 0 && ! -d "$src" ]]; then
        die "$EXIT_FAILED" "$src does not exist"
    fi

    if [[ "$method" == "rsync" ]]; then
        local -a args=(-a)
        local e
        for e in ${EXCLUDES[@]+"${EXCLUDES[@]}"}; do args+=("--exclude=/$e"); done
        if is_yes "$SYNC_DELETE"; then
            # Never delete top-level entries that public/ does not have:
            # PUBLIC_HTML often also holds addon-domain or subdomain folders,
            # other apps and verification files. --delete then only prunes
            # stale files inside the folders public/ ships (build/, css/, ...).
            local -a keep=()
            local d n
            if [[ -d "$dst" ]]; then
                local old_shopt
                old_shopt=$(shopt -p dotglob nullglob || true)
                shopt -s dotglob nullglob
                for d in "$dst"/*; do
                    n=${d##*/}
                    is_excluded "$n" && continue
                    [[ -e "$src/$n" ]] && continue
                    keep+=("$n")
                done
                eval "$old_shopt"
            fi
            if [[ ${#keep[@]} -gt 0 ]]; then
                say "    SYNC_DELETE: protecting ${#keep[@]} top-level entries of $dst that public/ does not have: ${keep[*]}"
                for n in "${keep[@]}"; do args+=("--exclude=/$n"); done
            fi
            args+=(--delete)
        fi
        run rsync "${args[@]}" "$src/" "$dst/"
        return 0
    fi

    # cp fallback: copy every top-level entry of public/ except the excluded
    # ones. With SYNC_DELETE=yes each copied directory is replaced as a whole
    # so stale build files do not pile up.
    local entry name
    local -a entries=()
    if [[ -d "$src" ]]; then
        local old_shopt
        old_shopt=$(shopt -p dotglob nullglob || true)
        shopt -s dotglob nullglob
        entries=("$src"/*)
        eval "$old_shopt"
    fi
    if [[ ${#entries[@]} -eq 0 ]]; then
        say "    (public/ is empty or not present yet)"
        return 0
    fi
    for entry in "${entries[@]}"; do
        name=${entry##*/}
        if is_excluded "$name"; then
            continue
        fi
        if is_yes "$SYNC_DELETE" && [[ -d "$entry" && -e "$dst/$name" ]]; then
            run rm -rf "${dst:?}/$name"
        fi
        run cp -R "$entry" "$dst/"
    done
}

step_maintenance_up() {
    [[ $IS_DOWN -eq 1 ]] || return 0
    step "Leaving maintenance mode"
    artisan up
    IS_DOWN=0
}

# ---------------------------------------------------------------------------
# Failure handling
# ---------------------------------------------------------------------------
on_err() {
    local rc=$?
    trap - ERR
    printf 'ERROR: step "%s" failed (exit %s)\n' "${CURRENT_STEP:-startup}" "$rc" >&2
    log_line "ERROR: step \"${CURRENT_STEP:-startup}\" failed (exit $rc)"
    exit "$EXIT_FAILED"
}

# Runs on every exit, including die() inside a step.
on_exit() {
    local rc=$?
    trap - EXIT ERR
    if [[ $rc -ne 0 && $IS_DOWN -eq 1 && $DRY_RUN -eq 0 ]]; then
        if is_yes "$UP_ON_FAILURE"; then
            warn "UP_ON_FAILURE=yes: bringing the site back up"
            "$PHP_BIN" artisan up || true
        else
            warn "The site is still in maintenance mode. Fix the problem, then run: cd $APP_DIR && $PHP_BIN artisan up"
        fi
    fi
    if [[ $LOCK_HELD -eq 1 && -n "$LOCK_DIR" ]]; then rm -rf "$LOCK_DIR"; fi
    exit "$rc"
}

main() {
    parse_args "$@"
    local cfg
    if cfg=$(find_config); then
        load_config "$cfg"
    else
        die "$EXIT_CONFIG" "No config file found. Copy deploy.conf.example to deploy.conf (or pass --config FILE)"
    fi
    apply_cli
    validate

    trap on_exit EXIT
    trap on_err ERR

    if [[ $DRY_RUN -eq 1 ]]; then
        say "Deploy plan (dry run, nothing will be changed)"
    else
        log_line "---- deploy started ----"
    fi
    say "    config: $cfg"
    say "    app:    $APP_DIR (branch $GIT_BRANCH)"

    preflight
    if [[ -d "$APP_DIR" ]]; then
        cd "$APP_DIR"
    fi
    acquire_lock

    step_prepare_dirs
    step_maintenance_down
    step_git
    step_composer
    step_migrate
    step_cache
    step_queue_restart
    step_sync_public
    step_maintenance_up

    CURRENT_STEP=""
    if [[ $DRY_RUN -eq 1 ]]; then
        say "Dry run complete."
    else
        say "Deploy finished successfully."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
