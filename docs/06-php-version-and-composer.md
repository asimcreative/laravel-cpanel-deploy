# 6. PHP version and Composer

## Which PHP version

| Laravel | Minimum PHP |
|---------|-------------|
| 11 | 8.2 |
| 12 | 8.2 |
| 13 | 8.3 |

Your own `composer.lock` may require more: the `php` constraint in
`composer.json` and your packages decide. When in doubt, use the newest PHP
version your host offers that your packages support.

Laravel also needs these PHP extensions, normally enabled on cPanel:
ctype, curl, dom, fileinfo, filter, hash, mbstring, openssl, pcre, pdo,
pdo_mysql, session, tokenizer, xml.

## Setting the version for the website

Depending on how the server is set up, cPanel shows one of:

- **MultiPHP Manager** (Software section): pick the domain, choose the
  version, Apply. It may add a block starting with `# php -- BEGIN cPanel`
  to `.htaccess`; leave it there.
- **Select PHP Version** (CloudLinux servers): choose the version and tick
  the extensions you need.

This sets the PHP used **by the website**. It does not necessarily change
the `php` command in SSH, Terminal or cron.

## The CLI PHP can be a different version

Check both:

```bash
php -v                      # what SSH/cron uses when you type "php"
```

and the version shown in MultiPHP Manager / Select PHP Version. If they
differ, artisan commands, Composer and cron jobs run on the wrong version.
Typical symptoms: `Composer detected issues in your platform: Your Composer
dependencies require a PHP version ">= 8.3.0"`, or syntax errors only on
the command line.

Use the full path of the right binary. Common locations on cPanel servers:

```bash
ls /opt/cpanel/            # EasyApache 4 versions: ea-php82, ea-php83, ...
ls /opt/alt/               # CloudLinux alt-php versions: php82, php83, ...
```

```bash
/opt/cpanel/ea-php83/root/usr/bin/php -v
/opt/alt/php83/usr/bin/php -v
```

On CloudLinux servers with "Select PHP Version", the plain `php` in your
SSH session usually follows your selection; on others it does not. Trust
`php -v`, not assumptions.

Use that path:

- in `deploy.conf`: `PHP_BIN=/opt/cpanel/ea-php83/root/usr/bin/php`
- in cron jobs (chapter 7)
- when running artisan by hand, or create a shell alias in `~/.bashrc`:
  `alias php='/opt/cpanel/ea-php83/root/usr/bin/php'` (aliases do not apply
  to cron or to scripts; use full paths there)

## Composer when `composer` is available

```bash
cd ~/laravel-app
composer install --no-dev --optimize-autoloader --no-interaction
```

A global `composer` command starts with whatever `php` comes first on the
PATH. If that is the wrong version, run Composer through the right PHP
binary with `composer.phar` (next section).

## Composer when it is not available: `composer.phar`

Install a private copy in your home directory. The official installer and
its integrity check are on <https://getcomposer.org/download/>; the commands
there end with `php composer-setup.php`. Run them with the PHP binary you
want and add the target location:

```bash
cd ~
# ...follow the download + hash-check steps from getcomposer.org, then:
/opt/cpanel/ea-php83/root/usr/bin/php composer-setup.php --install-dir="$HOME" --filename=composer.phar
rm composer-setup.php
```

Use it:

```bash
cd ~/laravel-app
/opt/cpanel/ea-php83/root/usr/bin/php ~/composer.phar install --no-dev --optimize-autoloader --no-interaction
```

`deploy.sh` finds `~/composer.phar` (or `~/laravel-app/composer.phar`,
`~/bin/composer.phar`) automatically and runs it with `PHP_BIN`.

If Composer runs out of memory, raise the limit for that command only:

```ini
# deploy.conf
COMPOSER_CMD="/opt/cpanel/ea-php83/root/usr/bin/php -d memory_limit=1G /home/USERNAME/composer.phar"
```

If the host forbids it or Composer fails with `proc_open(): ... has been
disabled`, use the next option.

## No Composer on the server at all: upload `vendor/`

Build `vendor/` on your computer and upload it:

1. Make Composer resolve packages for the **server's** PHP version, not your
   local one. In `composer.json`:

   ```json
   "config": {
       "platform": {
           "php": "8.3.0"
       }
   }
   ```

   (Use the server's version. Commit this so `composer.lock` matches.)
2. `composer install --no-dev --optimize-autoloader`
3. Zip `vendor/`, upload with File Manager into `~/laravel-app`, extract,
   delete the zip.
4. Deploy with `deploy.sh --no-composer` (or `COMPOSER_INSTALL=no`).

Re-upload `vendor/` whenever `composer.lock` changes, and run `composer
install` again locally without `--no-dev` afterwards to get your dev tools
back.

## Node.js and Vite assets

Most shared hosting has no Node.js for your account, so build front-end
assets locally (`npm run build`) and ship `public/build/` with the code.
Laravel's default `.gitignore` excludes `/public/build`; either upload that
folder separately, or remove the line on the branch you deploy from. Without
it, pages fail with `Vite manifest not found`.
