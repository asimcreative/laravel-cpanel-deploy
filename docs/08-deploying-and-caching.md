# 8. Deploying updates and caching

## Using `scripts/deploy.sh`

Install it once on the server:

```bash
cd ~
git clone https://github.com/asimcreative/laravel-cpanel-deploy.git
cp laravel-cpanel-deploy/deploy.conf.example ~/deploy.conf
chmod 600 ~/deploy.conf
nano ~/deploy.conf          # set APP_DIR, PUBLIC_HTML, PHP_BIN, GIT_BRANCH
```

(Without Git, upload `scripts/deploy.sh` and `deploy.conf.example` with File Manager. You still need SSH, Terminal or a cron job to run it.)

Preview, then deploy:

```bash
bash ~/laravel-cpanel-deploy/scripts/deploy.sh --config ~/deploy.conf --dry-run
bash ~/laravel-cpanel-deploy/scripts/deploy.sh --config ~/deploy.conf
```

Add `--migrate` when the release contains migrations. The dry run prints every command without running anything; secrets are masked.

### What a deploy does, in order

| Step | Command | Skip with |
|------|---------|-----------|
| Preflight | checks `APP_DIR`, `artisan`, `.env`, PHP, Composer, `PUBLIC_HTML` | (always) |
| Directories | `mkdir -p storage/... bootstrap/cache` | (always, harmless) |
| Maintenance on | `php artisan down --retry=60 [--secret=...]` | `--no-maintenance` |
| Code | `git fetch` + `git merge --ff-only` (or `git reset --hard` with `GIT_RESET=yes`) | `--no-pull` |
| Dependencies | `composer install --no-dev --optimize-autoloader --no-interaction --prefer-dist` | `--no-composer` |
| Migrations | `php artisan migrate --force` | off unless `--migrate` / `MIGRATE=yes` |
| Caches | `config:cache`, `route:cache`, `view:cache`, `event:cache` | `--no-cache` |
| Queue | `php artisan queue:restart` | `--no-queue-restart` |
| Layout A copy | `rsync -a public/ public_html/` or `cp -R` per entry | `--no-sync` or empty `PUBLIC_HTML` |
| Maintenance off | `php artisan up` | |

Safety features:

- A lock (`storage/framework/deploy.lock`) prevents two deploys running at once (exit code 4).
- `git merge --ff-only` refuses to deploy if someone edited tracked files on the server, instead of silently overwriting or merging them. This and the checked-out branch are checked before maintenance mode, so the site stays up (exit code 3).
- If any step fails, the script stops with exit code 1 and the site **stays in maintenance mode** so visitors never see a half-updated app. Fix the issue and run `php artisan up` (or rerun the deploy). Set `UP_ON_FAILURE=yes` if you prefer the site to come back up regardless.
- On the very first deploy, when `vendor/` does not exist yet, maintenance mode is skipped (artisan cannot run without `vendor/`).
- In layout A, `index.php`, `.htaccess`, `storage`, `.well-known`, `cgi-bin`, `.user.ini`, `php.ini`, `error_log` and `hot` in `public_html` are never overwritten or deleted.

### Maintenance mode bypass

Set `MAINTENANCE_SECRET=some-long-random-token` in `deploy.conf`. While the site is down, open `https://example.com/some-long-random-token` once; Laravel sets a cookie and you can check the site before everyone else. The script never prints the token.

## What the cache commands do

| Command | Effect | Remember |
|---------|--------|----------|
| `config:cache` | Merges all config into `bootstrap/cache/config.php`. | `.env` is **no longer read**. `env()` calls outside `config/` files return `null`. Re-run after editing `.env`. |
| `route:cache` | Compiles routes into one file, much faster route registration. | Re-run after route changes (every deploy). Two routes with the same name break it. |
| `view:cache` | Precompiles all Blade templates. | Avoids compile work on first visits. |
| `event:cache` | Caches discovered event listeners. | Re-run when listeners change. |
| `optimize` | Runs the config, route, view and event caching in one go (Laravel 11+). | Equivalent to the four above. |
| `optimize:clear` | Clears all of the above **and the application cache**. | Use when debugging; it also empties `cache` data such as rate limits. |

To clear only the compiled files: `php artisan config:clear`, `route:clear`, `view:clear`, `event:clear`.

Without SSH, deleting the files in `bootstrap/cache/` (except `.gitignore`) has the same effect as the `*:clear` commands for config, routes, events and packages; compiled views are in `storage/framework/views/`.

## Running a deploy without SSH

- **cPanel Git Version Control** (chapter 9) can run `deploy.sh` for you on every deployment through `.cpanel.yml`.
- A **one-time cron job** can run it: add a cron line with `bash /home/USERNAME/laravel-cpanel-deploy/scripts/deploy.sh --config /home/USERNAME/deploy.conf >> /home/USERNAME/deploy.log 2>&1`, wait for it to run, read `deploy.log`, then delete the cron job.

## Front-end assets

Build locally with `npm run build` and deploy `public/build/` with the code (chapter 6). In layout A, `deploy.sh` copies the new `build/` into `public_html`. Old hashed files stay there unless you set `SYNC_DELETE=yes`; they are harmless but use disk space.

## Rolling back

```bash
cd ~/laravel-app
git log --oneline -5                       # find the last good commit
php artisan down
git reset --hard <good-commit>
composer install --no-dev --optimize-autoloader
php artisan optimize
# layout A: copy public/ again (or rerun deploy.sh --no-pull)
php artisan up
```

Database migrations are not rolled back automatically. Take a database backup before deploys that migrate, so you can restore if needed.
