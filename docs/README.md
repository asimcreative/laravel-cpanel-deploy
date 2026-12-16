# Deploying Laravel to cPanel shared hosting

A step-by-step guide for Laravel 11, 12 and 13 on typical cPanel shared
hosting. Read the chapters in order the first time; later, jump to the one
you need.

| # | Chapter | What it covers |
|---|---------|----------------|
| 1 | [Overview and choosing a layout](01-overview-and-layouts.md) | Why the code must live outside `public_html`, layout A vs layout B |
| 2 | [Layout A: app outside, `public/` copied into `public_html`](02-layout-a-public-html.md) | Works on every cPanel account, including the primary domain |
| 3 | [Layout B: document root pointed at `public/`](03-layout-b-document-root.md) | Subdomains and addon domains where you can choose the document root |
| 4 | [`.env` and the application key](04-env-and-app-key.md) | Production `.env`, database names on cPanel, `key:generate` with or without SSH |
| 5 | [Storage link and permissions](05-storage-link-and-permissions.md) | `storage:link` when `symlink()` is disabled, correct permissions |
| 6 | [PHP version and Composer](06-php-version-and-composer.md) | Picking the PHP version, CLI PHP paths, Composer with and without SSH |
| 7 | [Scheduler and queues with cron](07-scheduler-and-queues.md) | `schedule:run` every minute, `queue:work --stop-when-empty` |
| 8 | [Deploying updates and caching](08-deploying-and-caching.md) | Using `scripts/deploy.sh`, what each cache command does, Vite assets |
| 9 | [cPanel Git Version Control and `.cpanel.yml`](09-git-version-control.md) | Push/pull deployments driven by cPanel itself |
| 10 | [Troubleshooting](10-troubleshooting.md) | 500 errors, 419 Page Expired, mixed content, `/storage` 404s, and more |

## Conventions used in this guide

- `USERNAME` is your cPanel username; your home directory is
  `/home/USERNAME` (on some servers `/home2/USERNAME` or similar; run
  `echo $HOME` in Terminal to check).
- `~/laravel-app` is where the Laravel project lives. Any name works, as long
  as it is **outside** `public_html`.
- `example.com` is your domain.
- Commands shown with `$` are run over SSH or in cPanel's **Terminal**
  (cPanel > Advanced > Terminal). Not every host enables SSH or Terminal; each
  chapter says what to do without them.
