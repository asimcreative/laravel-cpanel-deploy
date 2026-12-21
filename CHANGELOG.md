# Changelog

All notable changes to this project are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/).

## [1.0.2] - 2026-12-21

### Fixed

- Yes/no settings (`GIT_PULL`, `GIT_RESET`, `COMPOSER_INSTALL`, `MAINTENANCE`, `UP_ON_FAILURE`, `MIGRATE`, `CACHE`, `QUEUE_RESTART`, `SYNC_DELETE`) with an unrecognised value, such as a typo like `MIGRATE=yse`, now stop the deploy with exit code 2 instead of silently meaning "no". Covered by a new bats test.
- `deploy.conf`: a comment after a quoted value (`GIT_BRANCH="main" # production`) kept the quotes as part of the value, and two or more spaces before a comment (`MIGRATE=yes   # weekly`) left spaces at the end of it. A checked setting such as `GIT_BRANCH` then stopped the deploy with "invalid setting", and an unchecked one such as `COMPOSER_FLAGS` was passed on wrong.
- A wrong checked-out branch, tracked files modified on the server, and `SYNC_METHOD=rsync` without `rsync` installed are now found in the preflight checks. They used to stop the deploy after `artisan down`, which left the site in maintenance mode although nothing had been deployed. They exit with code 3 (preflight failed) like the other preflight checks, instead of 1, and `--dry-run` warns about them.

## [1.0.1] - 2026-12-16

### Fixed

- `SYNC_DELETE=yes` with rsync could delete top-level folders in `public_html` that `public/` does not have, such as addon-domain or subdomain document roots. Every such top-level entry is now passed to rsync as an exclude, so `--delete` only prunes stale files inside the folders `public/` ships. Covered by new bats tests.

### Changed

- README: the static "tests: bats" badge is replaced by a plain line on how to run the tests. `SYNC_DELETE` documentation updated in the README, `deploy.conf.example` and chapter 2.

## [1.0.0] - 2026-12-16

### Added

- `scripts/deploy.sh`: server-side deploy for Laravel on cPanel shared hosting. Git fast-forward (or opt-in hard reset), `composer install` (global `composer` or `composer.phar` run with a chosen PHP binary), maintenance mode with a masked bypass secret, opt-in `migrate --force`, config/route/view/event caching, `queue:restart`, and copying `public/` into `public_html` for layout A with `rsync` or a `cp` fallback.
- `--dry-run` plan output, preflight checks, a deploy lock, a parsed (never sourced) `deploy.conf`, documented exit codes, and failure handling that keeps the site in maintenance mode unless `UP_ON_FAILURE=yes`.
- `deploy.conf.example` with every setting documented.
- Templates: layout A `index.php`, hardened `.htaccess`, `.cpanel.yml` for cPanel Git Version Control, cron lines for the scheduler and queues.
- Ten-chapter guide in `docs/`: layouts A and B, `.env` and `APP_KEY`, storage links without `symlink()`, permissions, PHP versions and Composer, cron-based scheduler and queues, caching, Git Version Control, and troubleshooting.
- bats test suite with a stub `php` binary.

[1.0.2]: https://github.com/asimcreative/laravel-cpanel-deploy/releases/tag/v1.0.2
[1.0.1]: https://github.com/asimcreative/laravel-cpanel-deploy/releases/tag/v1.0.1
[1.0.0]: https://github.com/asimcreative/laravel-cpanel-deploy/releases/tag/v1.0.0
