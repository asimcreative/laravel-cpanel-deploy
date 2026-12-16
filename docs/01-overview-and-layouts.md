# 1. Overview and choosing a layout

## The one rule: only `public/` may be web-accessible

A Laravel project contains your `.env` (database password, `APP_KEY`, mail
and API credentials), your source code, `vendor/`, logs and uploaded files.
Only the `public/` directory is meant to be served by the web server; its
`index.php` is the single entry point.

The most common shared-hosting mistake is uploading the whole project into
`public_html` and adding a rewrite rule that sends requests into `public/`.
If that rule ever stops working (an `.htaccess` change, a server migration,
a LiteSpeed/Apache difference), files such as `/.env` or
`/storage/logs/laravel.log` become downloadable. Do not do it.

Instead, put the project **next to** `public_html`, never inside it:

```
/home/USERNAME/
├── laravel-app/          <- the whole Laravel project (not web-accessible)
│   ├── app/
│   ├── bootstrap/
│   ├── public/
│   ├── storage/
│   ├── vendor/
│   ├── .env
│   └── artisan
└── public_html/          <- the web root of your primary domain
```

There are two ways to connect the domain to `laravel-app/public`.

## Layout A: copy `public/` into `public_html`

```
/home/USERNAME/
├── laravel-app/                   the project
│   └── public/                    original public/ (kept, used by artisan & Vite)
└── public_html/                   a copy of laravel-app/public/ ...
    ├── index.php                  ... with this one file changed to point at ../laravel-app
    ├── .htaccess
    ├── build/                     Vite assets
    └── storage -> ../laravel-app/storage/app/public   (link, see chapter 5)
```

- Works on **every** cPanel account, including the primary domain, whose
  document root is fixed to `public_html` on most hosts.
- After each deploy, the contents of `public/` are copied into
  `public_html` again. `scripts/deploy.sh` does this for you and never
  overwrites the adjusted `index.php` or your `.htaccess`.
- `laravel-app/public/` stays in place, so `public_path()`, Vite's
  `manifest.json` lookup and `php artisan` keep working without any changes
  to the Laravel code.

Continue with [chapter 2](02-layout-a-public-html.md).

## Layout B: point the document root at `public/`

```
/home/USERNAME/
├── laravel-app/
│   └── public/          <- document root of app.example.com
└── public_html/         <- untouched, still serves example.com
```

- When you create a **subdomain** or **addon domain** in cPanel (Domains),
  the form has a "Document Root" field. Set it to `laravel-app/public` and
  nothing has to be copied: the web server serves `public/` directly.
- Whether you can change the document root of an existing domain, or of the
  primary domain, depends on the host and cPanel version. If the field is
  not editable, use layout A.
- Simplest to maintain: a deploy is "update code, run artisan commands".

Continue with [chapter 3](03-layout-b-document-root.md).

## Which one should I use?

| Situation | Use |
|-----------|-----|
| The app runs on the primary domain (`example.com`) | A (unless your host lets you change its document root) |
| The app runs on a subdomain or addon domain you are creating now | B |
| The host does not let you edit the document root | A |
| Several Laravel apps on one account | B for each (sub/addon domain), or A with one directory per app |

Both layouts use the same `.env`, permissions, cron and caching steps
(chapters 4 to 8).
