# Laravel cPanel Deploy: deploy Laravel to cPanel shared hosting safely

Laravel cPanel Deploy is a free, open-source guide and Bash deploy script for developers who host Laravel 11, 12 and 13 on cPanel shared hosting: the code stays outside `public_html`, only `public/` is exposed, and every release is one command. It is built by [Muhammad Asim Saleem](https://www.asimsaleem.dev).

[![CI](https://github.com/asimcreative/laravel-cpanel-deploy/actions/workflows/ci.yml/badge.svg)](https://github.com/asimcreative/laravel-cpanel-deploy/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Laravel 11 | 12 | 13](https://img.shields.io/badge/Laravel-11%20%7C%2012%20%7C%2013-FF2D20?logo=laravel&logoColor=white)
![Bash 4.2+](https://img.shields.io/badge/bash-4.2%2B-4EAA25?logo=gnubash&logoColor=white)
![cPanel](https://img.shields.io/badge/cPanel-shared%20hosting-FF6C2C?logo=cpanel&logoColor=white)

```bash
git clone https://github.com/asimcreative/laravel-cpanel-deploy.git ~/laravel-cpanel-deploy
bash ~/laravel-cpanel-deploy/scripts/deploy.sh --help
```

Shared hosting is still where a lot of Laravel apps live: client sites, small businesses, side projects. Most tutorials for it upload the whole project into `public_html`, which is one broken rewrite rule away from serving your `.env` to the world. This repository is a practical toolkit and guide for doing it properly:

- **A step-by-step guide** ([`docs/`](docs/README.md)) for two safe layouts, `.env`, `APP_KEY`, storage links when `symlink()` is disabled, permissions, PHP versions, Composer without SSH, cron-based scheduler and queues, caching, cPanel Git Version Control, and fixes for the errors everyone hits (500 after deploy, 419, mixed content, `/storage` 404s).
- **`scripts/deploy.sh`**: one command on the server that pulls the code, runs `composer install`, wraps everything in maintenance mode, optionally migrates, rebuilds caches, restarts queue workers and copies `public/` into `public_html`. With `--dry-run`, a lock, and safe failure handling.
- **Templates**: the adjusted `index.php`, a hardened `.htaccess`, a `.cpanel.yml` for Git Version Control, and ready-to-paste cron lines.

---

## Contents

- [The two layouts](#the-two-layouts)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [deploy.sh usage](#deploysh-usage)
- [Configuration](#configuration)
- [Examples](#examples)
- [Templates](#templates)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)
- [FAQ](#faq)
- [Running the tests](#running-the-tests)
- [License](#license)

## The two layouts

```
Layout A (works everywhere)              Layout B (sub/addon domains)
/home/USERNAME/                          /home/USERNAME/
├── laravel-app/      project            ├── laravel-app/
│   └── public/       original           │   └── public/   <- document root
└── public_html/      copy of public/    └── public_html/     (untouched)
    └── index.php     paths adjusted
```

- **Layout A**: the project lives in `~/laravel-app`; `public_html` gets a copy of `public/` with an `index.php` that points at `../laravel-app`. Works for the primary domain on any cPanel account.
- **Layout B**: when you create a subdomain or addon domain, set its document root to `laravel-app/public`. Nothing is copied.

Details and how to choose: [docs/01-overview-and-layouts.md](docs/01-overview-and-layouts.md).

## Requirements

- cPanel hosting with PHP 8.2+ (Laravel 11/12) or 8.3+ (Laravel 13) and the usual extensions (see [chapter 6](docs/06-php-version-and-composer.md)).
- A MySQL/MariaDB database created in cPanel.
- **For `deploy.sh`**: SSH or cPanel Terminal access, *or* cPanel Git Version Control (which runs it from `.cpanel.yml`), *or* a one-time cron job. `bash` 4.2+, and `git` if you deploy with Git. `rsync` is used when present, otherwise `cp`.
- **Composer** on the server, or a `composer.phar` in your home directory, or upload `vendor/` yourself (the guide covers all three).
- **No SSH at all?** The guide still works: every chapter has a File Manager / Cron Jobs route. You just will not use `deploy.sh`.

## Quick start

First deployment, layout A, with SSH (full walkthrough in [docs/02-layout-a-public-html.md](docs/02-layout-a-public-html.md)):

```bash
# 1. Code outside the web root
cd ~ && git clone https://github.com/you/your-app.git laravel-app
cd ~/laravel-app && cp .env.example .env && chmod 600 .env
nano .env                                   # APP_ENV=production, APP_DEBUG=false, APP_URL, DB_*
composer install --no-dev --optimize-autoloader
php artisan key:generate

# 2. Web root: copy public/, then drop in the templates from this repo
git clone https://github.com/asimcreative/laravel-cpanel-deploy.git ~/laravel-cpanel-deploy
cp -R ~/laravel-app/public/. ~/public_html/
cp ~/laravel-cpanel-deploy/templates/index.php ~/public_html/index.php
cp ~/laravel-cpanel-deploy/templates/.htaccess ~/public_html/.htaccess
ln -s ~/laravel-app/storage/app/public ~/public_html/storage

# 3. Database and caches
php artisan migrate --force
php artisan optimize
```

Then add the scheduler cron line from [`templates/cron.txt`](templates/cron.txt) in cPanel > Cron Jobs.

**Every deploy after that:**

```bash
cp ~/laravel-cpanel-deploy/deploy.conf.example ~/deploy.conf && chmod 600 ~/deploy.conf
nano ~/deploy.conf                          # once: APP_DIR, PUBLIC_HTML, PHP_BIN, GIT_BRANCH

bash ~/laravel-cpanel-deploy/scripts/deploy.sh --config ~/deploy.conf --dry-run
bash ~/laravel-cpanel-deploy/scripts/deploy.sh --config ~/deploy.conf --migrate
```

> If `php -v` in SSH shows a different version than the one your site uses, use the full path of the right PHP binary everywhere (`PHP_BIN` in `deploy.conf`, cron lines). See [chapter 6](docs/06-php-version-and-composer.md).

## deploy.sh usage

```
deploy.sh [options]

  -c, --config FILE     Config file (KEY=VALUE). Default search order:
                        $DEPLOY_CONFIG, ./deploy.conf, deploy.conf next to
                        the script, ~/.config/laravel-cpanel-deploy/deploy.conf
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
  -h, --help            Show help
  -V, --version         Show version
```

What a deploy does, in order:

1. **Preflight**: `APP_DIR` has `artisan` and `.env`; PHP runs; Composer and `git` are found; `PUBLIC_HTML` exists (layout A). A dry run reports problems as warnings; a real run stops before changing anything.
2. Creates missing `storage/` and `bootstrap/cache/` directories.
3. `php artisan down --retry=60 [--secret=...]`
4. `git fetch` + `git merge --ff-only origin/<branch>` (refuses if tracked files were edited on the server; `GIT_RESET=yes` uses `reset --hard`)
5. `composer install --no-dev --optimize-autoloader --no-interaction --prefer-dist`
6. `php artisan migrate --force` (only with `--migrate` / `MIGRATE=yes`)
7. `php artisan config:cache`, `route:cache`, `view:cache`, `event:cache`
8. `php artisan queue:restart`
9. Layout A: copies `public/` into `public_html` with `rsync` (or `cp`), never touching `index.php`, `.htaccess`, `storage`, `.well-known`, `cgi-bin`, `.user.ini`, `php.ini`, `error_log` or `hot`
10. `php artisan up`

If any step fails, the script exits with code 1 and **keeps the site in maintenance mode**, so visitors never see a half-deployed release (set `UP_ON_FAILURE=yes` to change that). Problems that can be seen up front, such as a wrong branch, files modified on the server or a missing `rsync`, stop the deploy in preflight with code 3 while the site is still up. On the very first deploy, when `vendor/` does not exist yet, maintenance mode is skipped automatically.

Exit codes: `0` ok, `1` a step failed, `2` invalid arguments/settings, `3` config missing or preflight failed, `4` another deploy is running.

## Configuration

`deploy.conf` is `KEY=VALUE` lines, **parsed, never executed**. Copy [`deploy.conf.example`](deploy.conf.example) (fully commented). Flags win over the file. `~` and `$HOME` are expanded in path settings.

| Setting | Default | Description |
|---------|---------|-------------|
| `APP_DIR` | (required) | Laravel project root, absolute path. Must not be inside `PUBLIC_HTML`. |
| `PUBLIC_HTML` | (empty) | Layout A: web root that receives `public/`. Empty = layout B. |
| `GIT_PULL` | `yes` | `no` when code arrives another way (`--no-pull`). |
| `GIT_REMOTE` / `GIT_BRANCH` | `origin` / `main` | What to deploy. |
| `GIT_RESET` | `no` | `yes`: `git reset --hard` instead of fast-forward only. |
| `PHP_BIN` | `php` | CLI PHP matching the site's version, e.g. `/opt/cpanel/ea-php83/root/usr/bin/php`. |
| `COMPOSER_CMD` | (auto) | Auto: `composer.phar` in `APP_DIR`, `~`, `~/bin` (run with `PHP_BIN`), else `composer`. |
| `COMPOSER_INSTALL` | `yes` | `no` if you upload `vendor/` (`--no-composer`). |
| `COMPOSER_FLAGS` | `--no-dev --optimize-autoloader --no-interaction --prefer-dist` | |
| `MAINTENANCE` | `yes` | Use `artisan down`/`up`. |
| `MAINTENANCE_SECRET` | (empty) | Bypass token (`https://site/<token>`); never printed. |
| `MAINTENANCE_RETRY` | `60` | `Retry-After` seconds sent with the 503. |
| `UP_ON_FAILURE` | `no` | `yes`: bring the site up even if a step failed. |
| `MIGRATE` | `no` | `yes`: always migrate (`--migrate`). |
| `CACHE` | `yes` | Rebuild caches (`--no-cache`). |
| `CACHE_COMMANDS` | `config:cache route:cache view:cache event:cache` | Artisan commands to run. |
| `QUEUE_RESTART` | `yes` | Run `queue:restart`. |
| `SYNC_METHOD` | `auto` | `auto`, `rsync` or `cp`. |
| `SYNC_DELETE` | `no` | rsync: `--delete`, but only inside entries that `public/` also has; excluded names and every other top-level file or folder in `public_html` (addon-domain and subdomain folders, other apps) are protected. cp: replace copied directories whole. |
| `PUBLIC_SYNC_EXCLUDE` | `index.php .htaccess storage hot .user.ini php.ini .well-known cgi-bin error_log` | Top-level names in `public_html` never overwritten or deleted. |
| `LOG_FILE` | (empty) | Also append output to this file. |

`deploy.conf` contains no secrets except the optional maintenance token; database credentials stay in the app's `.env`. Still, keep it `chmod 600` and outside the web root.

## Examples

```bash
# Preview without changing anything
deploy.sh -c ~/deploy.conf --dry-run

# Release with migrations
deploy.sh -c ~/deploy.conf --migrate

# Deploy another branch
deploy.sh -c ~/deploy.conf --branch release

# Code already updated by cPanel Git Version Control (.cpanel.yml)
deploy.sh -c ~/deploy.conf --no-pull

# vendor/ uploaded by hand, no Composer on the server
deploy.sh -c ~/deploy.conf --no-composer

# Only rebuild caches and re-copy public/ (no git, no composer)
deploy.sh -c ~/deploy.conf --no-pull --no-composer
```

A dry run looks like this (paths shortened):

```
Deploy plan (dry run, nothing will be changed)
    config: /home/USERNAME/deploy.conf
    app:    /home/USERNAME/laravel-app (branch main)
==> Preflight checks
    PHP 8.3.14 (/opt/cpanel/ea-php83/root/usr/bin/php)
    Composer: /opt/cpanel/ea-php83/root/usr/bin/php /home/USERNAME/composer.phar
    Layout A: public/ is copied into /home/USERNAME/public_html
==> Ensuring storage and bootstrap/cache directories exist
    [dry-run] $ mkdir -p storage/app/public storage/framework/cache/data ...
==> Entering maintenance mode
    (bypass URL: APP_URL/<MAINTENANCE_SECRET>; value hidden)
    [dry-run] $ /opt/cpanel/ea-php83/root/usr/bin/php artisan down --retry=60 --secret=********
==> Updating code from origin/main
    [dry-run] $ git fetch --prune origin main
    [dry-run] $ git merge --ff-only origin/main
==> Installing Composer dependencies
    [dry-run] $ /opt/cpanel/ea-php83/root/usr/bin/php /home/USERNAME/composer.phar install --no-dev ...
==> Rebuilding Laravel caches
    [dry-run] $ ... artisan config:cache
    [dry-run] $ ... artisan route:cache
    [dry-run] $ ... artisan view:cache
    [dry-run] $ ... artisan event:cache
==> Signalling queue workers to restart
    [dry-run] $ ... artisan queue:restart
==> Copying public/ into /home/USERNAME/public_html (rsync)
    [dry-run] $ rsync -a --exclude=/index.php --exclude=/.htaccess ... /home/USERNAME/laravel-app/public/ /home/USERNAME/public_html/
==> Leaving maintenance mode
    [dry-run] $ ... artisan up
Dry run complete.
```

## Templates

| File | Use |
|------|-----|
| [`templates/index.php`](templates/index.php) | `public_html/index.php` for layout A: Laravel's stock front controller pointing at `~/laravel-app`. |
| [`templates/.htaccess`](templates/.htaccess) | Laravel's rewrite rules + dotfile blocking (keeps `/.well-known/` for AutoSSL) + optional, proxy-aware HTTPS redirect. |
| [`templates/.cpanel.yml`](templates/.cpanel.yml) | cPanel Git Version Control: copy the repo into `~/laravel-app`, then run `deploy.sh --no-pull`. |
| [`templates/cron.txt`](templates/cron.txt) | `schedule:run` every minute, `queue:work --stop-when-empty`, with a `flock` variant. |

## Troubleshooting

Short version; the full list with explanations is in [docs/10-troubleshooting.md](docs/10-troubleshooting.md).

| Symptom | Usual cause and fix |
|---------|---------------------|
| 500 right after deploy | Stale or uploaded `bootstrap/cache/config.php` (`php artisan config:clear`), `vendor/` missing or built for another PHP version, wrong paths in `public_html/index.php`, missing `APP_KEY`. Read `storage/logs/laravel.log`. |
| 419 Page Expired | `SESSION_SECURE_COOKIE=true` without HTTPS, `www`/non-`www` mismatch, `sessions` table missing, config cached with old values. |
| Mixed content | `APP_URL` not `https://`; behind Cloudflare, trust proxies in `bootstrap/app.php`. |
| `/storage/...` images 404 | In layout A the link must be `public_html/storage`; `symlink()` disabled: use `ln -s` or a one-time cron job; symlinks not followed: write uploads into the web root (chapter 5). |
| `Vite manifest not found` | Build assets locally and deploy `public/build/`. |
| Composer complains about the PHP version | CLI `php` differs from the site's PHP. Set `PHP_BIN` and use `composer.phar`. |
| Site stuck on "Service Unavailable" after a failed deploy | Intentional. Fix the error shown, then `php artisan up`. |
| `Another deploy is running` (exit 4) | A deploy is in progress, or a crashed one left `storage/framework/deploy.lock`; it is removed automatically if its process is gone. |

## Security notes

- **Nothing but `public/` is web-accessible** in both layouts. Never put the project inside `public_html`; `deploy.sh` refuses an `APP_DIR` inside `PUBLIC_HTML`.
- **`.env` stays out of Git and out of the web root**, `chmod 600`. The template `.htaccess` also denies dotfiles, as a second layer.
- **`APP_DEBUG=false`** in production.
- `deploy.sh` never prints secrets: the maintenance bypass token is masked in all output, including dry runs. It holds no database credentials.
- The config file is parsed, not sourced, so it cannot execute code; unknown keys are reported and ignored.
- `git merge --ff-only` (the default) refuses to deploy over files that were modified on the server, which also surfaces unexpected changes such as an injected backdoor, instead of silently keeping or merging them.
- Avoid `777` permissions; on shared servers they let other accounts write to your files (chapter 5).
- Use a read-only deploy key for private repositories.

## FAQ

### Is Laravel cPanel Deploy free?

Yes. It is open source under the MIT License. It is a guide plus a Bash script and templates, not a Composer package: clone the repository on the server (or copy the files you need) and run `scripts/deploy.sh`.

### Which Laravel, PHP and Bash versions does it support?

Laravel 11, 12 and 13, on PHP 8.2+ (Laravel 11 and 12) or PHP 8.3+ (Laravel 13). `deploy.sh` needs `bash` 4.2 or newer; CI runs ShellCheck and the bats tests on the runner's current bash and again on bash 4.2.

### Can I deploy Laravel to cPanel without SSH?

Yes. Every chapter of the guide has a File Manager and Cron Jobs route. `deploy.sh` itself needs SSH or cPanel Terminal, cPanel Git Version Control (through `.cpanel.yml`), or a one-time cron job.

### Should I upload the whole Laravel project into `public_html`?

No. That is one broken rewrite rule away from serving your `.env`. Keep the project outside the web root and expose only `public/`, as in layout A or B; `deploy.sh` refuses an `APP_DIR` inside `PUBLIC_HTML`.

### What happens if a deploy fails halfway?

The script exits with code 1 and keeps the site in maintenance mode, so visitors never see a half-deployed release. Fix the error it shows, then run `php artisan up` (or set `UP_ON_FAILURE=yes` to change that behaviour).

### How do I fix `/storage` images that return 404 on shared hosting?

In layout A the link must be `public_html/storage`. If `symlink()` is disabled for PHP, create the link with `ln -s` or a one-time cron job; [chapter 5](docs/05-storage-link-and-permissions.md) covers hosts that do not follow symlinks at all.

## Running the tests

The tests use [bats](https://github.com/bats-core/bats-core) and a stub `php` binary, so no server, PHP or Composer is needed. They cover argument and config parsing, layout validation, the exact dry-run plan and step order, secret masking, the `cp` copy logic against temporary directories, failure handling, the lock, and a real `git` fast-forward against a local bare repository.

```bash
npx bats tests/      # or: bats tests/
```

## License

[MIT](LICENSE) © 2026 Muhammad Asim Saleem · [asimsaleem.dev](https://www.asimsaleem.dev)
