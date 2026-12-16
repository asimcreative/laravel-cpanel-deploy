# 10. Troubleshooting

Always look at the real error first:

- `~/laravel-app/storage/logs/laravel.log` (or `laravel-YYYY-MM-DD.log` with
  the `daily` channel)
- `error_log` files that PHP writes in the directory of the script that
  failed (for example `~/public_html/error_log`)
- cPanel > Metrics > **Errors** (the web server's error log for your
  account)

Never turn on `APP_DEBUG=true` on a public site for long; if you must,
switch it off right after reading the error and run
`php artisan config:cache`.

---

## 500 Internal Server Error right after deploying

Work through these in order:

1. **Stale config cache.** `bootstrap/cache/config.php` was built with old
   values, or was uploaded from your computer (with local paths such as
   `C:\laragon\...` or `/Users/...`).
   Fix: `php artisan config:clear` (or delete the files in
   `bootstrap/cache/` except `.gitignore`), then `php artisan config:cache`
   on the server. Never upload `bootstrap/cache/*.php` from your machine.
2. **Missing `vendor/`** or one built for another PHP version. The log or
   `error_log` shows `vendor/autoload.php: Failed to open stream`, or
   `Composer detected issues in your platform`.
   Fix: run `composer install` on the server with the right PHP (chapter 6),
   or rebuild `vendor/` with `config.platform.php` set to the server's
   version.
3. **Wrong PHP version for the site.** Check MultiPHP Manager / Select PHP
   Version against the requirement in chapter 6.
4. **Wrong paths in `public_html/index.php`** (layout A). The error mentions
   `/home/USERNAME/vendor/autoload.php` or similar. Fix `$laravelRoot` in
   `index.php` (chapter 2).
5. **`APP_KEY` missing.** The log says `No application encryption key has
   been specified`. Run `php artisan key:generate` once (chapter 4).
6. **Permissions.** World-writable files/directories (`777`) or files not
   owned by your user can make PHP refuse to run. Reset to `755`/`644`
   (chapter 5).
7. **`.htaccess` directives the host does not allow.** If the 500 started
   after editing `.htaccess`, comment out the last change. `Options
   +SymLinksIfOwnerMatch` or `Options +FollowSymLinks` are a common culprit.
8. **`storage/` not writable or missing directories.** The log says
   `The stream or file ".../laravel.log" could not be opened` or
   `Please provide a valid cache path`. Create the directories (chapter 5);
   `deploy.sh` does this automatically.

---

## 419 Page Expired on forms or login

The CSRF token in the form does not match the session, usually because the
session cookie is not being stored or sent back.

- **HTTPS vs HTTP.** `SESSION_SECURE_COOKIE=true` while the site is served
  over plain HTTP means the browser never sends the cookie back. Get SSL
  working (cPanel > SSL/TLS Status) and force HTTPS, or set it to `false`.
- **`www` vs non-`www`, or the wrong `SESSION_DOMAIN`.** Leave
  `SESSION_DOMAIN` empty (`null`) unless you need the cookie shared across
  subdomains; redirect one host name to the other so users always use the
  same one, and match `APP_URL` to it.
- **Sessions cannot be written.** With `SESSION_DRIVER=database`, the
  `sessions` table must exist (`php artisan migrate --force`). With `file`,
  `storage/framework/sessions` must exist and be writable.
- **Cached config with old values.** Run `php artisan config:cache` after
  changing `.env`.
- **A page cached by a proxy or the browser.** Cloudflare "Cache Everything"
  or similar rules serve the HTML of another visitor, including their CSRF
  token. Exclude HTML pages that contain forms from such rules.
- **Long-open pages.** Tokens expire with the session (`SESSION_LIFETIME`,
  in minutes). Reload the page and submit again.

---

## Mixed content warnings / CSS and JS load over `http://`

The page is served over HTTPS but Laravel generates `http://` URLs.

1. Set `APP_URL=https://example.com` and run `php artisan config:cache`.
2. If the site is behind Cloudflare or another proxy that terminates SSL,
   Laravel sees plain HTTP from the proxy. Trust the proxy so it honours
   `X-Forwarded-Proto`. Laravel 11+ (`bootstrap/app.php`):

   ```php
   ->withMiddleware(function (Middleware $middleware): void {
       $middleware->trustProxies(at: '*');
   })
   ```

   Trusting `*` is fine on shared hosting when all traffic arrives through
   your proxy; list the proxy's IP ranges instead if you can.
3. As a last resort, force the scheme in `AppServiceProvider::boot()`:

   ```php
   use Illuminate\Support\Facades\URL;

   if ($this->app->isProduction()) {
       URL::forceScheme('https');
   }
   ```

4. Enable the "force HTTPS" block in `templates/.htaccess` so nobody stays on
   `http://`.
5. Hard-coded `http://` URLs in your own Blade templates or in database
   content (e.g. editor images) must be fixed there.

---

## Images under `/storage/...` return 404 (or 403)

1. **The link does not exist or is in the wrong place.** In layout A it must
   be `~/public_html/storage`, not `~/laravel-app/public/storage`
   (chapter 5). Check with `ls -l ~/public_html/storage`.
2. **The link was copied as a folder.** If `public_html/storage` is a normal
   directory, files uploaded later do not appear in it. Move its contents
   into `storage/app/public`, delete it, recreate the link.
3. **Symlinks are not followed (403).** Uncomment
   `Options +SymLinksIfOwnerMatch` in `.htaccess`. If that gives a 500, the
   host does not allow it: use option 3 of chapter 5 (no symlink, write
   uploads directly into the web root).
4. **Wrong URL.** `Storage::url()` builds URLs from `APP_URL`. If images
   point at `http://localhost/storage/...`, fix `APP_URL` and run
   `php artisan config:cache`.
5. **The file is on another disk.** Files stored with the default `local`
   disk (`storage/app/private` in Laravel 11+) are private by design and are
   never reachable by URL. Store public files with `->store('path', 'public')`.

---

## `Vite manifest not found at: .../public/build/manifest.json`

The compiled assets were not deployed. Run `npm run build` locally and
upload or commit `public/build` (chapter 6). In layout A, the manifest must
exist in `~/laravel-app/public/build/` (Laravel reads it there); the copy in
`public_html/build/` is what browsers download. `deploy.sh` keeps both in
sync. Also make sure `public/hot` does not exist on the server: it makes
Laravel try to load assets from a Vite dev server.

---

## `symlink() has been disabled for security reasons`

`php artisan storage:link` cannot work on this host. Create the link with
`ln -s` (SSH, Terminal or a one-time cron job) or avoid the link entirely.
All options are in chapter 5.

---

## `SQLSTATE[HY000] [1045] Access denied for user`

- Use the full prefixed names: `USERNAME_dbuser`, `USERNAME_dbname`.
- Check the user was **added to the database** with privileges (MySQL
  Databases > "Add User To Database").
- Use `DB_HOST=localhost` (chapter 4).
- Quote passwords containing `#`, spaces or `$` in `.env`.
- Run `php artisan config:cache` after fixing `.env`.

## `SQLSTATE[42000]: Syntax error ... 1071 Specified key was too long`

Older MySQL/MariaDB versions have a shorter index length limit for
`utf8mb4`. In `AppServiceProvider::boot()`:

```php
use Illuminate\Support\Facades\Schema;

Schema::defaultStringLength(191);
```

## Scheduled tasks or queued jobs never run

- The cron line uses a relative path or plain `php` that is the wrong
  version: use absolute paths (chapter 7).
- Check what cron prints: temporarily log to `storage/logs/cron.log`.
- `php artisan schedule:list` shows whether tasks are registered.
- Jobs stuck: `php artisan queue:failed` and `storage/logs/laravel.log`.

## The deploy script stopped and the site shows "Service Unavailable"

That is maintenance mode, kept on deliberately after a failed step. Read the
error printed by `deploy.sh`, fix it, then either rerun the deploy or run
`php artisan up` in `~/laravel-app`.
