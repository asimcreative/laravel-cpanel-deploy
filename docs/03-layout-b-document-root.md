# 3. Layout B: document root pointed at `public/`

Result:

```
~/laravel-app/          the project
~/laravel-app/public/   document root of app.example.com
```

Nothing is copied and `index.php` is not modified.

## Step 1: put the project in place

Same as layout A, step 2: clone it into `~/laravel-app` with Git, use cPanel Git Version Control (chapter 9), or upload a zip that includes `vendor/` and `public/build/`.

## Step 2: create the domain with the right document root

In cPanel > **Domains** (on older versions: **Subdomains** or **Addon Domains**), create the domain and set **Document Root** to:

```
laravel-app/public
```

The path is relative to your home directory. Some cPanel versions pre-fill a document root such as `public_html/app.example.com`; replace it before submitting.

To change the document root of a domain that already exists, look for the pencil/"Manage" action next to its document root in the Domains list. If the field cannot be edited (common for the primary domain), use layout A.

## Step 3: `.env`, dependencies, storage

```bash
cd ~/laravel-app
# create .env first: see chapter 4
composer install --no-dev --optimize-autoloader
php artisan storage:link
php artisan migrate --force
php artisan config:cache && php artisan route:cache && php artisan view:cache && php artisan event:cache
```

In this layout `php artisan storage:link` creates the link in the right place (`laravel-app/public/storage`). If it fails with `symlink() has been disabled for security reasons`, see [chapter 5](05-storage-link-and-permissions.md).

## Step 4: `.htaccess`

Laravel's stock `public/.htaccess` works as-is. If you want the dotfile blocking and the optional HTTPS redirect, replace `laravel-app/public/.htaccess` with [`templates/.htaccess`](../templates/.htaccess) and commit it to your repository so every deploy keeps it.

## Step 5: SSL

Make sure the new domain has a certificate (cPanel > **SSL/TLS Status**; run AutoSSL if it is pending). AutoSSL validates via `http://app.example.com/.well-known/...`, which now lives inside `laravel-app/public`; the template `.htaccess` keeps that path reachable.

## Step 6: automate deploys

In `deploy.conf`, leave `PUBLIC_HTML` empty:

```ini
APP_DIR=~/laravel-app
PUBLIC_HTML=
```

`deploy.sh` then skips the copy step. See [chapter 8](08-deploying-and-caching.md).
