#!/usr/bin/env bats
#
# Tests for scripts/deploy.sh. No server, PHP or Composer is needed: php is
# replaced by tests/stubs/php, which only records how it was called.
#
# Run: npx bats tests/        (or: bats tests/)

setup() {
    REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    SCRIPT="$REPO/scripts/deploy.sh"
    T="$BATS_TEST_TMPDIR"
    # Copy the stub and mark it executable: a checkout made on Windows may
    # not carry the executable bit.
    STUBS="$T/stubs"
    mkdir -p "$STUBS"
    cp "$REPO/tests/stubs/"* "$STUBS/"
    chmod +x "$STUBS"/*
    PHP="$STUBS/php"
    export HOME="$T/home"
    unset DEPLOY_CONFIG
    export STUB_LOG="$T/php.log"
    : >"$STUB_LOG"

    APP="$HOME/laravel-app"
    PUB="$HOME/public_html"
    make_app "$APP"
    mkdir -p "$PUB/.well-known/acme-challenge" "$PUB/build/assets"
    printf '<?php // custom front controller\nrequire __DIR__."/../laravel-app/bootstrap/app.php";\n' >"$PUB/index.php"
    echo "# custom public_html htaccess" >"$PUB/.htaccess"
    echo "token" >"$PUB/.well-known/acme-challenge/abc"
    echo "old" >"$PUB/build/assets/app-OLD.js"

    write_config
    cd "$T"
}

make_app() {
    local app=$1
    mkdir -p "$app/public/css" "$app/public/build/assets" "$app/vendor"
    echo "#!/usr/bin/env php" >"$app/artisan"
    echo "APP_KEY=base64:test" >"$app/.env"
    echo "<?php // stock laravel index" >"$app/public/index.php"
    echo "# stock laravel htaccess" >"$app/public/.htaccess"
    echo "http://localhost:5173" >"$app/public/hot"
    echo "body{}" >"$app/public/css/app.css"
    echo "{}" >"$app/public/build/manifest.json"
    echo "new" >"$app/public/build/assets/app-NEW.js"
    echo "User-agent: *" >"$app/public/robots.txt"
    echo "<?php" >"$app/vendor/autoload.php"
    echo "phar" >"$app/composer.phar"
}

# write_config [EXTRA LINES...]
write_config() {
    {
        echo "APP_DIR=$APP"
        echo "PUBLIC_HTML=$PUB"
        echo "PHP_BIN=$PHP"
        echo "SYNC_METHOD=cp"
        echo "MAINTENANCE_SECRET=Sup3rS3cretBypass"
        for line in "$@"; do echo "$line"; done
    } >"$T/deploy.conf"
}

deploy() { bash "$SCRIPT" --config "$T/deploy.conf" "$@"; }

# Commands shown by a dry run, without the prefix.
planned() { printf '%s\n' "$output" | sed -n 's/^    \[dry-run\] \$ //p'; }

# ------------------------------------------------------------- CLI basics

@test "--help prints usage and exits 0" {
    run bash "$SCRIPT" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: deploy.sh [options]"* ]]
    [[ "$output" == *"--dry-run"* ]]
}

@test "--version" {
    run bash "$SCRIPT" --version
    [ "$status" -eq 0 ]
    [ "$output" = "deploy.sh 1.0.1" ]
}

@test "unknown argument exits 2" {
    run deploy --frobnicate
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown argument: --frobnicate"* ]]
}

@test "--branch without a value exits 2" {
    run deploy --branch
    [ "$status" -eq 2 ]
}

@test "no config file found exits 3" {
    mkdir -p "$T/empty" && cd "$T/empty"
    run bash "$SCRIPT" --dry-run
    [ "$status" -eq 3 ]
    [[ "$output" == *"No config file found"* ]]
}

@test "DEPLOY_CONFIG environment variable is honoured" {
    DEPLOY_CONFIG="$T/deploy.conf" run bash "$SCRIPT" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"config: $T/deploy.conf"* ]]
}

@test "missing APP_DIR in config exits 3" {
    echo "PHP_BIN=$PHP" >"$T/deploy.conf"
    run deploy --dry-run
    [ "$status" -eq 3 ]
    [[ "$output" == *"APP_DIR is not set"* ]]
}

@test "dangerous layouts are rejected" {
    write_config "PUBLIC_HTML=$APP/public"
    run deploy --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"that is layout B"* ]]

    write_config "APP_DIR=$PUB/laravel-app"
    run deploy --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"inside PUBLIC_HTML"* ]]

    write_config "PUBLIC_HTML=$HOME"
    run deploy --dry-run
    [ "$status" -eq 2 ]
}

@test "yes/no settings with an unknown value are rejected" {
    write_config "MIGRATE=yse"
    run deploy --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"MIGRATE must be yes or no (got 'yse')"* ]]

    write_config "SYNC_DELETE=maybe"
    run deploy --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"SYNC_DELETE must be yes or no"* ]]

    write_config "MIGRATE=Yes" "GIT_RESET=OFF" "CACHE=1" "QUEUE_RESTART=false" "UP_ON_FAILURE="
    run deploy --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"migrate --force"* ]]
}

@test "comments after a config value are ignored, quoted or not" {
    write_config 'GIT_BRANCH="release" # production' "GIT_REMOTE='upstream'  # not origin" \
        'MIGRATE=yes   # aligned comment' 'COMPOSER_FLAGS="--no-dev" # "quoted" words'
    run deploy --dry-run
    [ "$status" -eq 0 ]
    planned | grep -qx "git fetch --prune upstream release"
    planned | grep -qx "$PHP artisan migrate --force"
    planned | grep -qx "$PHP $APP/composer.phar install --no-dev"

    # A "#" inside quotes, or without a space before it, belongs to the value.
    write_config 'COMPOSER_FLAGS="--no-dev #x"' 'CACHE_COMMANDS=a#b'
    run deploy --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"CACHE_COMMANDS entry 'a#b'"* ]]
    write_config 'COMPOSER_FLAGS="--no-dev #x"'
    run deploy --dry-run
    planned | grep -qx "$PHP $APP/composer.phar install --no-dev #x"
}

@test "config file is parsed, not executed" {
    write_config 'GIT_BRANCH=$(touch '"$T"'/pwned)' 'NOT_A_SETTING=1'
    run deploy --dry-run
    [ ! -e "$T/pwned" ]
    [[ "$output" == *"Unknown setting 'NOT_A_SETTING'"* ]]
    [ "$status" -eq 2 ]
}

# ---------------------------------------------------------- dry-run plans

@test "dry run prints the full plan in the right order and changes nothing" {
    run deploy --dry-run
    [ "$status" -eq 0 ]
    plan=$(planned)
    expected="mkdir -p storage/app/public storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs bootstrap/cache
$PHP artisan down --retry=60 --secret=********
git fetch --prune origin main
git merge --ff-only origin/main
$PHP $APP/composer.phar install --no-dev --optimize-autoloader --no-interaction --prefer-dist
$PHP artisan config:cache
$PHP artisan route:cache
$PHP artisan view:cache
$PHP artisan event:cache
$PHP artisan queue:restart"
    [ "$(printf '%s\n' "$plan" | head -n 10)" = "$expected" ]
    [ "$(printf '%s\n' "$plan" | tail -n 1)" = "$PHP artisan up" ]
    printf '%s\n' "$plan" | grep -qx "cp -R $APP/public/css $PUB/"
    printf '%s\n' "$plan" | grep -qx "cp -R $APP/public/build $PUB/"
    printf '%s\n' "$plan" | grep -qx "cp -R $APP/public/robots.txt $PUB/"
    ! printf '%s\n' "$plan" | grep -q "public/index.php"
    ! printf '%s\n' "$plan" | grep -q "public/.htaccess"
    ! printf '%s\n' "$plan" | grep -q "public/hot"

    ! grep -q artisan "$STUB_LOG"
    [ ! -d "$APP/storage" ]
    [ ! -e "$PUB/css" ]
}

@test "maintenance secret is never printed" {
    run deploy --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" != *"Sup3rS3cretBypass"* ]]
    [[ "$output" == *"--secret=********"* ]]
}

@test "migrations are opt-in and run after composer, before caching" {
    run deploy --dry-run
    ! planned | grep -q "migrate"

    run deploy --dry-run --migrate
    [ "$status" -eq 0 ]
    plan=$(planned)
    composer_line=$(printf '%s\n' "$plan" | grep -n "composer.phar install" | cut -d: -f1)
    migrate_line=$(printf '%s\n' "$plan" | grep -nx "$PHP artisan migrate --force" | cut -d: -f1)
    cache_line=$(printf '%s\n' "$plan" | grep -nx "$PHP artisan config:cache" | cut -d: -f1)
    [ "$composer_line" -lt "$migrate_line" ]
    [ "$migrate_line" -lt "$cache_line" ]

    write_config "MIGRATE=yes"
    run deploy --dry-run --no-migrate
    ! planned | grep -q "migrate"
}

@test "--no-* flags remove their steps" {
    run deploy --dry-run --no-pull --no-composer --no-maintenance --no-cache --no-queue-restart --no-sync
    [ "$status" -eq 0 ]
    [ "$(planned | wc -l)" -eq 1 ]
    planned | grep -q "^mkdir -p storage"
}

@test "layout B (no PUBLIC_HTML) never copies files" {
    write_config "PUBLIC_HTML="
    run deploy --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Layout B"* ]]
    ! planned | grep -Eq "^(cp|rsync) "
}

@test "--branch and GIT_RESET change the git commands" {
    run deploy --dry-run --branch release
    planned | grep -qx "git fetch --prune origin release"
    planned | grep -qx "git merge --ff-only origin/release"

    write_config "GIT_RESET=yes" "GIT_REMOTE=upstream"
    run deploy --dry-run
    planned | grep -qx "git reset --hard upstream/main"
}

@test "composer: composer.phar wins, COMPOSER_CMD overrides" {
    rm "$APP/composer.phar"
    write_config "COMPOSER_CMD=/opt/bin/composer2 --no-ansi"
    run deploy --dry-run
    planned | grep -qx "/opt/bin/composer2 --no-ansi install --no-dev --optimize-autoloader --no-interaction --prefer-dist"

    echo phar >"$HOME/composer.phar"
    write_config
    run deploy --dry-run
    planned | grep -qx "$PHP $HOME/composer.phar install --no-dev --optimize-autoloader --no-interaction --prefer-dist"
}

@test "rsync method uses anchored excludes and optional --delete" {
    write_config "SYNC_METHOD=rsync" "SYNC_DELETE=yes"
    run deploy --dry-run
    [ "$status" -eq 0 ]
    planned | grep -qx "rsync -a --exclude=/index.php --exclude=/.htaccess --exclude=/storage --exclude=/hot --exclude=/.user.ini --exclude=/php.ini --exclude=/.well-known --exclude=/cgi-bin --exclude=/error_log --delete $APP/public/ $PUB/"
}

@test "rsync --delete protects top-level entries that public/ does not have" {
    mkdir -p "$PUB/shop.example.com" "$PUB/blog"
    echo "addon site" >"$PUB/shop.example.com/index.php"
    echo "verify" >"$PUB/google123.html"
    write_config "SYNC_METHOD=rsync" "SYNC_DELETE=yes"
    run deploy --dry-run
    [ "$status" -eq 0 ]
    planned | grep -qx "rsync -a --exclude=/index.php --exclude=/.htaccess --exclude=/storage --exclude=/hot --exclude=/.user.ini --exclude=/php.ini --exclude=/.well-known --exclude=/cgi-bin --exclude=/error_log --exclude=/blog --exclude=/google123.html --exclude=/shop.example.com --delete $APP/public/ $PUB/"
    [[ "$output" == *"SYNC_DELETE: protecting 3 top-level entries"* ]]
}

@test "rsync without SYNC_DELETE adds no extra excludes" {
    mkdir -p "$PUB/shop.example.com"
    write_config "SYNC_METHOD=rsync"
    run deploy --dry-run
    [ "$status" -eq 0 ]
    planned | grep -qx "rsync -a --exclude=/index.php --exclude=/.htaccess --exclude=/storage --exclude=/hot --exclude=/.user.ini --exclude=/php.ini --exclude=/.well-known --exclude=/cgi-bin --exclude=/error_log $APP/public/ $PUB/"
}

@test "dry run still works when APP_DIR does not exist; a real run refuses" {
    write_config "APP_DIR=$HOME/not-there"
    run deploy --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"would stop a real deploy"* ]]

    run deploy
    [ "$status" -eq 3 ]
    [[ "$output" == *"APP_DIR does not exist"* ]]
}

@test "a real run refuses when .env is missing" {
    rm "$APP/.env"
    run deploy --no-pull
    [ "$status" -eq 3 ]
    [[ "$output" == *".env is missing"* ]]
}

# ------------------------------------------------------- real runs (stubs)

@test "real run: artisan steps in order, public/ copied, protected files untouched" {
    run deploy --no-pull
    [ "$status" -eq 0 ]
    [[ "$output" == *"Deploy finished successfully."* ]]

    calls=$(grep -v -- ' -r ' "$STUB_LOG")
    expected="php artisan down --retry=60 --secret=Sup3rS3cretBypass
php $APP/composer.phar install --no-dev --optimize-autoloader --no-interaction --prefer-dist
php artisan config:cache
php artisan route:cache
php artisan view:cache
php artisan event:cache
php artisan queue:restart
php artisan up"
    [ "$calls" = "$expected" ]

    [ -f "$PUB/css/app.css" ]
    [ -f "$PUB/build/manifest.json" ]
    [ -f "$PUB/build/assets/app-NEW.js" ]
    [ -f "$PUB/robots.txt" ]
    [ ! -e "$PUB/hot" ]
    grep -q "custom front controller" "$PUB/index.php"
    grep -q "custom public_html htaccess" "$PUB/.htaccess"
    [ -f "$PUB/.well-known/acme-challenge/abc" ]
    [ -f "$PUB/build/assets/app-OLD.js" ]

    [ -d "$APP/storage/framework/sessions" ]
    [ -d "$APP/bootstrap/cache" ]
    [ ! -e "$APP/storage/framework/deploy.lock" ]
}

@test "real run with SYNC_DELETE=yes (cp) replaces copied directories" {
    write_config "SYNC_DELETE=yes"
    run deploy --no-pull
    [ "$status" -eq 0 ]
    [ ! -e "$PUB/build/assets/app-OLD.js" ]
    [ -f "$PUB/build/assets/app-NEW.js" ]
    [ -f "$PUB/.well-known/acme-challenge/abc" ]
    grep -q "custom front controller" "$PUB/index.php"
}

@test "a failing step exits 1 and leaves the site in maintenance mode" {
    export STUB_FAIL_ON="config:cache"
    run deploy --no-pull
    [ "$status" -eq 1 ]
    [[ "$output" == *'step "Rebuilding Laravel caches" failed'* ]]
    [[ "$output" == *"still in maintenance mode"* ]]
    grep -q "artisan down" "$STUB_LOG"
    ! grep -q "artisan up" "$STUB_LOG"
    [ ! -e "$APP/storage/framework/deploy.lock" ]
}

@test "UP_ON_FAILURE=yes brings the site back up after a failure" {
    export STUB_FAIL_ON="config:cache"
    write_config "UP_ON_FAILURE=yes"
    run deploy --no-pull
    [ "$status" -eq 1 ]
    grep -q "artisan up" "$STUB_LOG"
}

@test "first deploy without vendor/ skips maintenance mode" {
    rm -rf "$APP/vendor"
    run deploy --no-pull
    [ "$status" -eq 0 ]
    [[ "$output" == *"skipping maintenance mode"* ]]
    ! grep -q "artisan down" "$STUB_LOG"
    ! grep -q "artisan up" "$STUB_LOG"
}

@test "a running deploy holds a lock (exit 4)" {
    mkdir -p "$APP/storage/framework/deploy.lock"
    echo "$$" >"$APP/storage/framework/deploy.lock/pid"
    run deploy --no-pull
    [ "$status" -eq 4 ]
    [[ "$output" == *"Another deploy is running"* ]]
}

@test "real git pull: fast-forwards to the remote branch, refuses a dirty tree" {
    command -v git >/dev/null || skip "git not installed"
    local G=(git -c user.name=tester -c user.email= -c init.defaultBranch=main -c core.autocrlf=false)

    rm -rf "$APP"
    "${G[@]}" init -q --bare "$T/origin.git"
    "${G[@]}" clone -q "$T/origin.git" "$T/work"
    make_app "$T/work"
    rm "$T/work/.env" "$T/work/composer.phar"
    printf '.env\n/vendor\n/storage\n/bootstrap/cache\n' >"$T/work/.gitignore"
    (cd "$T/work" && "${G[@]}" add -A && "${G[@]}" commit -qm "initial" && "${G[@]}" push -q origin HEAD:main)

    "${G[@]}" clone -q --branch main "$T/origin.git" "$APP"
    echo "APP_KEY=base64:test" >"$APP/.env"
    mkdir -p "$APP/vendor" && echo "<?php" >"$APP/vendor/autoload.php"

    echo "v2" >"$T/work/public/release.txt"
    (cd "$T/work" && "${G[@]}" add -A && "${G[@]}" commit -qm "release two" && "${G[@]}" push -q origin HEAD:main)

    run deploy --no-composer
    [ "$status" -eq 0 ]
    [ -f "$APP/public/release.txt" ]
    [ -f "$PUB/release.txt" ]
    [[ "$output" == *"release two"* ]]

    # Both of these stop in preflight, before the site goes down.
    : >"$STUB_LOG"
    echo "hacked" >>"$APP/artisan"
    run deploy --no-composer
    [ "$status" -eq 3 ]
    [[ "$output" == *"Tracked files were modified"* ]]
    [[ "$output" != *"maintenance mode"* ]]
    [ "$(grep -c "artisan down" "$STUB_LOG")" -eq 0 ]

    run deploy --no-composer --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Tracked files were modified"*"would stop a real deploy"* ]]

    "${G[@]}" -C "$APP" checkout -q -- artisan
    "${G[@]}" -C "$APP" checkout -q -b hotfix
    run deploy --no-composer
    [ "$status" -eq 3 ]
    [[ "$output" == *"Checked-out branch is 'hotfix', expected 'main'"* ]]
    [ "$(grep -c "artisan down" "$STUB_LOG")" -eq 0 ]
}

@test "SYNC_METHOD=rsync without rsync stops before maintenance mode" {
    local path="$PATH" tool
    if command -v rsync >/dev/null; then
        # A PATH with the tools the script needs, but no rsync.
        path="$T/bin"
        mkdir "$path"
        for tool in bash dirname cat grep tr mkdir rm date; do
            ln -s "$(command -v "$tool")" "$path/$tool"
        done
    fi
    write_config "SYNC_METHOD=rsync"
    run env PATH="$path" bash "$SCRIPT" --config "$T/deploy.conf" --no-pull
    [ "$status" -eq 3 ]
    [[ "$output" == *"rsync is not installed"* ]]
    [ "$(grep -c "artisan down" "$STUB_LOG")" -eq 0 ]
}
