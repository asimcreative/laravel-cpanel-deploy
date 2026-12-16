# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-16

### Added

- `scripts/deploy.sh`: server-side deploy for Laravel on cPanel shared
  hosting. Git fast-forward (or opt-in hard reset), `composer install`
  (global `composer` or `composer.phar` run with a chosen PHP binary),
  maintenance mode with a masked bypass secret, opt-in `migrate --force`,
  config/route/view/event caching, `queue:restart`, and copying `public/`
  into `public_html` for layout A with `rsync` or a `cp` fallback.
- `--dry-run` plan output, preflight checks, a deploy lock, a parsed (never
  sourced) `deploy.conf`, documented exit codes, and failure handling that
  keeps the site in maintenance mode unless `UP_ON_FAILURE=yes`.
- `deploy.conf.example` with every setting documented.
- Templates: layout A `index.php`, hardened `.htaccess`, `.cpanel.yml` for
  cPanel Git Version Control, cron lines for the scheduler and queues.
- Ten-chapter guide in `docs/`: layouts A and B, `.env` and `APP_KEY`,
  storage links without `symlink()`, permissions, PHP versions and Composer,
  cron-based scheduler and queues, caching, Git Version Control, and
  troubleshooting.
- bats test suite with a stub `php` binary.

[1.0.0]: https://github.com/asimcreative/laravel-cpanel-deploy/releases/tag/v1.0.0
