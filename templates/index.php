<?php

/*
|--------------------------------------------------------------------------
| public_html/index.php for "layout A"
|--------------------------------------------------------------------------
|
| Layout A keeps the Laravel project OUTSIDE the web root:
|
|   /home/USERNAME/laravel-app/     <- the whole project (app, vendor, .env)
|   /home/USERNAME/public_html/     <- a copy of laravel-app/public/
|
| This file replaces public/index.php inside public_html. It is identical to
| Laravel 11/12/13's stock front controller, except that it points at the
| project directory instead of "__DIR__/..".
|
| Only change $laravelRoot if your project is not in ~/laravel-app.
| deploy.sh never overwrites this file (index.php is in PUBLIC_SYNC_EXCLUDE).
|
*/

use Illuminate\Foundation\Application;
use Illuminate\Http\Request;

define('LARAVEL_START', microtime(true));

// public_html lives in your home directory, so dirname(__DIR__) is /home/USERNAME.
$laravelRoot = dirname(__DIR__).'/laravel-app';

// For an addon domain whose document root is e.g. ~/public_html/shop.example.com
// (two levels below your home directory) use:
// $laravelRoot = dirname(__DIR__, 2).'/laravel-shop';

// Determine if the application is in maintenance mode...
if (file_exists($maintenance = $laravelRoot.'/storage/framework/maintenance.php')) {
    require $maintenance;
}

// Register the Composer autoloader...
require $laravelRoot.'/vendor/autoload.php';

// Bootstrap Laravel and handle the request...
/** @var Application $app */
$app = require_once $laravelRoot.'/bootstrap/app.php';

$app->handleRequest(Request::capture());
