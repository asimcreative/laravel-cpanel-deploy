# 7. Scheduler and queues with cron

Shared hosting does not let you run long-lived processes such as
Supervisor-managed `queue:work` daemons, but every cPanel account has
**Cron Jobs** (cPanel > Advanced > Cron Jobs). Two cron lines cover almost
every app. Ready-to-paste lines are in [`templates/cron.txt`](../templates/cron.txt).

## Before you start

- Find the right PHP binary (chapter 6). The examples use
  `/usr/local/bin/php`; replace it if your site uses a different version.
- In the Cron Jobs page, set **Cron Email** to an address you read, at
  least while testing. cPanel emails whatever a job prints.
- Under "Add New Cron Job", choose **Once Per Minute (\* \* \* \* \*)** in
  Common Settings, then paste only the command.

## The scheduler: every minute

```
cd /home/USERNAME/laravel-app && /usr/local/bin/php artisan schedule:run >> /dev/null 2>&1
```

Laravel decides which scheduled tasks are due. In Laravel 11+ tasks are
defined in `routes/console.php`:

```php
use Illuminate\Support\Facades\Schedule;

Schedule::command('sitemap:generate')->daily();
Schedule::command('model:prune')->daily();
```

Test it once by hand: `php artisan schedule:list` shows what is scheduled,
and `php artisan schedule:run` runs what is due now.

## Queues: `queue:work --stop-when-empty`

If `QUEUE_CONNECTION` is `database` (the Laravel 11+ default) or `redis`,
jobs wait until a worker picks them up. Without a daemon, start a worker
every minute that drains the queue and exits:

```
cd /home/USERNAME/laravel-app && /usr/local/bin/php artisan queue:work --stop-when-empty --max-time=55 --tries=3 >> /dev/null 2>&1
```

- `--stop-when-empty` exits as soon as there is nothing left.
- `--max-time=55` exits before the next minute's run starts, so workers do
  not pile up when the queue is busy.
- `--tries=3` retries failed jobs, then moves them to `failed_jobs`
  (`php artisan queue:failed` lists them).

To be strictly sure two workers never overlap, wrap it with `flock`
(available on most Linux servers, check with `which flock`):

```
cd /home/USERNAME/laravel-app && /usr/bin/flock -n storage/framework/queue-worker.lock /usr/local/bin/php artisan queue:work --stop-when-empty --max-time=55 --tries=3 >> /dev/null 2>&1
```

### Alternative: start the worker from the scheduler

Keep only the `schedule:run` cron line and add to `routes/console.php`:

```php
Schedule::command('queue:work --stop-when-empty --max-time=55 --tries=3')
    ->everyMinute()
    ->withoutOverlapping()
    ->runInBackground();
```

`withoutOverlapping()` uses a cache lock, so your cache store must work
(the `database` or `file` cache is fine).

### Jobs that take longer than a minute

Set `--max-time` and `--timeout` for your slowest job and accept that
workers can overlap, or use the `flock` version so only one runs at a time.
Also check `retry_after` in `config/queue.php` is larger than your longest
job, or a still-running job gets picked up a second time.

### Do I need a worker at all?

With `QUEUE_CONNECTION=sync`, jobs run immediately inside the web request.
That is simpler but makes users wait for slow jobs such as sending mail.
For small sites it is a valid choice.

## After deploying new code

Long-running workers keep old code in memory. `deploy.sh` runs
`php artisan queue:restart`, which tells workers to exit after their
current job; the next cron run starts fresh ones with the new code.

## Debugging cron

- Temporarily redirect output to a file instead of `/dev/null`:
  `>> /home/USERNAME/laravel-app/storage/logs/cron.log 2>&1`
- Use absolute paths everywhere. Cron does not load your `.bashrc`, aliases,
  or the PATH you have in Terminal.
- A literal `%` in a crontab command means "newline" to cron; escape it as
  `\%` (for example in `date +\%F`).
- The server's cron runs in the server's time zone. Laravel uses `timezone`
  from `config/app.php` for schedule times.
