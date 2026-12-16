# 4. `.env` and the application key

`.env` lives in `~/laravel-app/.env`, never in `public_html`, and is never
committed to Git.

## Create the database first

In cPanel > **MySQL Databases** (or **MySQL Database Wizard**):

1. Create a database. cPanel prefixes it with your username, e.g.
   `USERNAME_shop`.
2. Create a user with a strong password, e.g. `USERNAME_shopuser`.
3. Add the user to the database with **ALL PRIVILEGES**.

Use the full, prefixed names in `.env`.

## A production `.env`

Start from your project's `.env.example`:

```bash
cd ~/laravel-app
cp .env.example .env
chmod 600 .env
```

Then edit it (cPanel File Manager's editor, or `nano .env`). The values that
matter on shared hosting:

```ini
APP_NAME="My App"
APP_ENV=production
APP_DEBUG=false
APP_URL=https://example.com

LOG_CHANNEL=stack
LOG_STACK=daily
LOG_LEVEL=error

DB_CONNECTION=mysql
DB_HOST=localhost
DB_PORT=3306
DB_DATABASE=USERNAME_shop
DB_USERNAME=USERNAME_shopuser
DB_PASSWORD="your-strong-password"

SESSION_DRIVER=database
SESSION_SECURE_COOKIE=true
CACHE_STORE=database
QUEUE_CONNECTION=database
```

Why these values:

- **`APP_DEBUG=false`** in production. With `true`, an error page can show
  environment variables and stack traces to visitors.
- **`APP_URL`** must be the exact public URL, with `https://` and with or
  without `www` exactly as visitors use it. It is used for the links Laravel builds,
  `Storage::url()` and queued mail.
- **`DB_HOST=localhost`**, not `127.0.0.1`. cPanel creates database users
  for the host `localhost`; `localhost` connects through the local socket,
  while `127.0.0.1` forces TCP, which can fail with "Access denied" on some
  servers.
- **Quote passwords** that contain spaces, `#` or `$`.
- Laravel 11+ defaults sessions, cache and queues to the **`database`**
  driver. They need their tables, which the default migrations create, so
  run `php artisan migrate --force`. `file` also works on shared hosting
  for sessions and cache.
- **`SESSION_SECURE_COOKIE=true`** only once HTTPS works; on plain HTTP it
  causes 419 errors (chapter 10).
- `LOG_STACK=daily` rotates `storage/logs/laravel-YYYY-MM-DD.log` instead of
  growing one file forever, which matters with disk quotas.

## Generate `APP_KEY`

**With SSH or Terminal:**

```bash
cd ~/laravel-app
php artisan key:generate
```

This writes `APP_KEY=base64:...` into `.env`. Run it **once**. Generating a
new key on a live site invalidates all sessions, and anything you encrypted
with `Crypt` can no longer be decrypted.

**Without SSH:** generate the key on your computer and paste it into the
server's `.env` with File Manager:

```bash
php artisan key:generate --show
```

Copying the key from your local `.env` is fine for a first deploy, but a
separate key per environment is better practice.

## After every `.env` change

If you have run `php artisan config:cache` (deploy.sh does), Laravel reads
the cached copy in `bootstrap/cache/config.php` and **ignores `.env`**.
After editing `.env`, run:

```bash
php artisan config:cache
```

Without SSH, delete `~/laravel-app/bootstrap/cache/config.php` in File
Manager; Laravel then reads `.env` directly again.

## Protecting `.env`

- `chmod 600 .env`: on cPanel servers PHP normally runs as your own user
  (PHP-FPM, suPHP or LSAPI), so only your user needs access. If the site
  shows a 500 error right after this change, your server runs PHP as a
  different user; use `640` or ask your host.
- Layout A keeps `.env` outside the web root. The template `.htaccess` also
  denies dotfiles, as a second line of defense.
- Never put real credentials in `.env.example`; it is committed to Git.
