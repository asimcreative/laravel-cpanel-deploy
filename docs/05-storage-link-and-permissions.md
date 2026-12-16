# 5. Storage link and permissions

## Why the storage link exists

Files stored on Laravel's `public` disk (avatars, uploads) are written to
`storage/app/public`. To make them reachable at
`https://example.com/storage/...`, the web root needs a `storage` entry that
points there. `php artisan storage:link` creates that symlink using PHP's
`symlink()` function.

Where the link has to be:

| Layout | Link location | Target |
|--------|---------------|--------|
| A | `~/public_html/storage` | `~/laravel-app/storage/app/public` |
| B | `~/laravel-app/public/storage` | `~/laravel-app/storage/app/public` |

In layout A, `php artisan storage:link` creates the link in
`laravel-app/public`, which is not your web root, so use one of the options
below instead.

## Option 1: `ln -s` over SSH or Terminal (recommended)

Many hosts disable PHP's `symlink()` (you see
`symlink() has been disabled for security reasons`), but the shell command
`ln` still works:

```bash
# Layout A
ln -s ~/laravel-app/storage/app/public ~/public_html/storage

# Layout B
ln -s ~/laravel-app/storage/app/public ~/laravel-app/public/storage
```

Check it: `ls -l ~/public_html/storage` should show `storage -> /home/USERNAME/laravel-app/storage/app/public`.

If `~/public_html/storage` already exists as a real directory (for example
because it was copied from `public/` before), move its contents into
`~/laravel-app/storage/app/public` and remove it before creating the link.

## Option 2: no SSH: a one-time cron job

Cron jobs run shell commands even when SSH is disabled.

1. cPanel > **Cron Jobs** > Add New Cron Job, "Once Per Minute".
2. Command (layout A):

   ```
   ln -sfn /home/USERNAME/laravel-app/storage/app/public /home/USERNAME/public_html/storage
   ```

3. Wait two minutes, confirm in File Manager that `public_html/storage`
   exists (File Manager shows it as a link), then **delete the cron job**.

## Option 3: no symlinks at all: write uploads straight into the web root

If links are not followed on your server at all (images under `/storage`
return 403 even though the link exists, and `Options +SymLinksIfOwnerMatch`
in `.htaccess` does not help), point the `public` disk at a real directory
inside the web root. In `config/filesystems.php`:

```php
'public' => [
    'driver' => 'local',
    'root' => env('PUBLIC_DISK_ROOT', storage_path('app/public')),
    'url' => env('APP_URL').'/storage',
    'visibility' => 'public',
    'throw' => false,
],
```

and in the server's `.env` (layout A):

```ini
PUBLIC_DISK_ROOT=/home/USERNAME/public_html/storage
```

Then `mkdir ~/public_html/storage` and move existing files from
`storage/app/public` into it. Your local machine keeps the default.
`deploy.sh` never overwrites or deletes `public_html/storage` (it is in
`PUBLIC_SYNC_EXCLUDE`). Run `php artisan config:cache` afterwards.

Trade-off: uploaded files now live in the web root, so include
`public_html/storage` in your backups and never let users upload executable
files (validate MIME types and extensions).

## Option 4: changing the link location for `storage:link`

If `symlink()` is enabled and you prefer to keep using `php artisan
storage:link` in layout A, tell Laravel where the web root is. In
`config/filesystems.php`:

```php
'links' => [
    env('PUBLIC_STORAGE_LINK', public_path('storage')) => storage_path('app/public'),
],
```

and in the server's `.env`:

```ini
PUBLIC_STORAGE_LINK=/home/USERNAME/public_html/storage
```

## Permissions

On cPanel shared hosting PHP almost always runs **as your own cPanel user**
(PHP-FPM, suPHP, LSAPI). Your user already owns every file it uploaded or
created, so standard permissions are enough:

| Path | Permission |
|------|------------|
| Directories | `755` |
| Files | `644` |
| `.env` | `600` (or `640`, see chapter 4) |
| `storage/` and `bootstrap/cache/` | writable by your user: `755` dirs / `644` files is fine |

**Never use `777`.** It makes files writable by other accounts on a shared
server, and with suPHP-style handlers PHP refuses to run files in
world-writable directories, which shows up as a 500 error.

Reset permissions with:

```bash
cd ~/laravel-app
find . -path ./vendor -prune -o -type d -exec chmod 755 {} +
find . -path ./vendor -prune -o -type f -exec chmod 644 {} +
chmod 600 .env
chmod 755 artisan    # optional: lets you run ./artisan
```

Without SSH, File Manager's **Permissions** action does the same per item.

If `storage/` or `bootstrap/cache/` are missing (they are partly gitignored),
create them:

```bash
mkdir -p storage/app/public storage/framework/{cache/data,sessions,views} storage/logs bootstrap/cache
```

`deploy.sh` creates them automatically on every run.
