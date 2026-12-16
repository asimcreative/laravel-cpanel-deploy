# 2. Layout A: app outside, `public/` copied into `public_html`

Result:

```
~/laravel-app/     the project (code, vendor, .env, storage)
~/public_html/     a copy of laravel-app/public/ with an adjusted index.php
```

## Step 1: back up and clear `public_html`

If `public_html` already contains a site, download a backup first
(cPanel > Files > Backup, or File Manager > Compress > Download).

Keep these if they exist, they belong to cPanel or the host:

- `.well-known/` (SSL certificate validation)
- `cgi-bin/`
- `.user.ini` / `php.ini` (PHP settings written by MultiPHP INI Editor)
- the block inside `.htaccess` that starts with `# php -- BEGIN cPanel` and
  ends with `# php -- END cPanel`, if present

## Step 2: get the project into `~/laravel-app`

**With SSH or Terminal** (recommended):

```bash
cd ~
git clone https://github.com/you/your-app.git laravel-app
cd laravel-app
```

For a private repository, create a deploy key: run
`ssh-keygen -t ed25519 -f ~/.ssh/laravel_deploy -N ""`, add the `.pub` file as
a read-only deploy key on GitHub/GitLab, and clone with the `git@...` URL.
cPanel's **SSH Access** page can also generate and authorize keys.
Alternatively, use cPanel's Git Version Control feature (chapter 9).

**Without SSH:** on your computer, run `composer install --no-dev
--optimize-autoloader` (see chapter 6 for PHP version matching) and build
your front-end assets (`npm run build`). Zip the project **including
`vendor/` and `public/build/`, excluding `node_modules/` and `.env`**,
upload the zip to your home directory with File Manager, and extract it into
`laravel-app`.

## Step 3: create `.env`

Follow [chapter 4](04-env-and-app-key.md), then come back.

## Step 4: install dependencies

```bash
cd ~/laravel-app
composer install --no-dev --optimize-autoloader
```

If `composer` is not available or runs with the wrong PHP version, see
[chapter 6](06-php-version-and-composer.md). Skip this step if you uploaded
`vendor/`.

## Step 5: copy `public/` into `public_html`

```bash
cp -R ~/laravel-app/public/. ~/public_html/
```

Without SSH: in File Manager, open `laravel-app/public`, select all (enable
"Show Hidden Files" in Settings so `.htaccess` is included), and **Copy** to
`/public_html`.

## Step 6: replace `public_html/index.php`

The stock `index.php` loads `__DIR__.'/../vendor/autoload.php'`, which from
`public_html` would point at your home directory. Replace
`~/public_html/index.php` with [`templates/index.php`](../templates/index.php)
from this repository. It is the stock Laravel 11/12/13 front controller with
one variable:

```php
$laravelRoot = dirname(__DIR__).'/laravel-app';
```

`dirname(__DIR__)` is your home directory, because `public_html` sits
directly in it. If the project directory has another name, change
`laravel-app`. For an addon domain whose document root is
`~/public_html/shop.example.com`, the project is two levels up:
`dirname(__DIR__, 2).'/laravel-shop'`.

Leave `~/laravel-app/public/index.php` unchanged.

## Step 7: install the `.htaccess`

Replace `~/public_html/.htaccess` with
[`templates/.htaccess`](../templates/.htaccess). It is Laravel's stock file plus:

- dotfiles (`.env`, `.git/`) blocked, `/.well-known/` still allowed for SSL
- an optional, proxy-aware "force HTTPS" block (uncomment it once SSL works)

If cPanel had added a `# php -- BEGIN cPanel ... # php -- END cPanel` block,
paste it back in unchanged.

## Step 8: storage, permissions, migrations

```bash
cd ~/laravel-app
ln -s ~/laravel-app/storage/app/public ~/public_html/storage
php artisan migrate --force
php artisan config:cache && php artisan route:cache && php artisan view:cache && php artisan event:cache
```

Notes:

- `php artisan storage:link` would create the link in `laravel-app/public`,
  which is not your web root in this layout; that is why the link is made by
  hand. No SSH, or `symlink()` disabled? See
  [chapter 5](05-storage-link-and-permissions.md).
- Use the PHP binary that matches your site (chapter 6) instead of `php` if
  they differ.
- Take a database backup before running migrations on an existing database.

Open `https://example.com`. If you see an error, go to
[chapter 10](10-troubleshooting.md).

## Step 9: automate the next deploys

Copy `scripts/deploy.sh` to the server, create `deploy.conf` with
`PUBLIC_HTML=~/public_html`, and from now on deploy with one command. See
[chapter 8](08-deploying-and-caching.md).

## What happens to files I keep only in `public_html`?

`deploy.sh` copies `public/` over `public_html` but never touches the names
listed in `PUBLIC_SYNC_EXCLUDE` (`index.php`, `.htaccess`, `storage`,
`.well-known`, `cgi-bin`, `.user.ini`, `php.ini`, `error_log`, `hot`). Other
files that exist only in `public_html` are left alone. With `SYNC_DELETE=yes`,
stale files are removed only inside the folders that `public/` also has (such
as `build/`); top-level files and folders that `public/` does not have, such
as addon-domain or subdomain folders, are never deleted.
