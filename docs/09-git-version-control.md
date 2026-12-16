# 9. cPanel Git Version Control and `.cpanel.yml`

cPanel's **Git Version Control** (Files > Git Version Control) can clone a
repository onto the server and run deployment tasks that you define in a
`.cpanel.yml` file at the top level of the repository.

It is useful when SSH is disabled, or when you want deploys started from
the cPanel interface.

## How it works

1. In Git Version Control, choose **Create** and either clone a remote
   repository (GitHub, GitLab, ...) or create an empty one you push to.
   Choose a **Repository Path** that is **not** inside `public_html`, for
   example `repositories/my-app`.
2. The tasks in `.cpanel.yml` run when a deployment happens:
   - for a repository cloned from a remote ("pull deployment"): click
     **Manage** > **Pull or Deploy** > **Update from Remote**, then
     **Deploy HEAD Commit**;
   - for a repository you push to directly ("push deployment"): a push
     triggers the deployment automatically.
3. Deployment requires that `.cpanel.yml` is committed at the top level
   and that the repository on the server has no uncommitted changes.

Private remotes need an SSH key: generate one in cPanel > **SSH Access**
(or with `ssh-keygen` in Terminal), add the public key as a deploy key on
the Git host, and clone with the `git@...` URL.

## Recommended setup: repository, then copy into `~/laravel-app`

Keep the cPanel-managed repository as a clean "staging" copy and let the
tasks copy the code into `~/laravel-app`, then run `deploy.sh --no-pull`.
This keeps `.env`, `vendor/`, `storage/` and uploaded files out of the
repository directory, so cPanel's "clean working tree" requirement is always
met.

1. Put [`templates/.cpanel.yml`](../templates/.cpanel.yml) at the top level
   of your Laravel repository. Replace `USERNAME`.
2. Install this toolkit once at `~/laravel-cpanel-deploy` and create
   `~/deploy.conf` (chapter 8) with `GIT_PULL=no` (or rely on `--no-pull`,
   which the template passes).
3. Create `~/laravel-app/.env` (chapter 4).
4. Commit, push, and deploy from the cPanel interface.

The template:

```yaml
---
deployment:
  tasks:
    - export APP_DIR=/home/USERNAME/laravel-app
    - /bin/mkdir -p $APP_DIR
    - /usr/bin/rsync -a --exclude=.git --exclude=.env --exclude=/vendor --exclude=/node_modules --exclude=/storage/app --exclude=/storage/framework --exclude=/storage/logs --exclude=/bootstrap/cache/*.php ./ $APP_DIR/
    - /bin/bash /home/USERNAME/laravel-cpanel-deploy/scripts/deploy.sh --config /home/USERNAME/deploy.conf --no-pull
```

Why the excludes: `storage/app`, `storage/framework` and `storage/logs` hold
uploads, sessions and logs on the server; `vendor/` is built by Composer on
the server; `bootstrap/cache/*.php` are caches built on the server.
`deploy.sh` recreates any missing `storage` directories.

Note that the rsync above does not delete files that you removed from the
repository. That is deliberate (safe for a first setup); add `--delete` once
you are confident, since the excludes protect the server-only paths.

### If `/usr/bin/rsync` does not exist

Check with `which rsync` in Terminal, or try a deployment and read the log.
Replace the rsync line with a plain copy, then remove the copied `.git`
directory:

```yaml
    - /bin/cp -R ./. $APP_DIR/
    - /bin/rm -rf $APP_DIR/.git
```

This is safe because a Laravel repository does not contain `.env`,
`vendor/` or runtime files (they are gitignored), so nothing on the server
is overwritten except the code itself.

### Without Composer on the server

Upload `vendor/` to `~/laravel-app` once (chapter 6) and add
`--no-composer` to the `deploy.sh` line. Re-upload `vendor/` when
`composer.lock` changes.

## Seeing what happened

cPanel keeps deployment logs; the Git Version Control **Manage** page shows
the last deployment and links to its log (on many servers the logs are in
`~/.cpanel/logs/`). `deploy.sh` output appears there. You can also set
`LOG_FILE=~/deploy.log` in `deploy.conf`.

## Simpler variant: Layout A with no toolkit

If you only need to publish files and run nothing else, a task list can be
just copies, for example `- /bin/cp -R public/. /home/USERNAME/public_html/`.
For Laravel you almost always need Composer, cache rebuilding and the
`index.php` handling, which is why the recommended setup calls `deploy.sh`.
