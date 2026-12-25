<?php
$lines = ['garden', bin2hex($_SERVER['REQUEST_METHOD']), bin2hex($_SERVER['REQUEST_URI']), bin2hex(file_get_contents('php://input'))];
foreach (apache_request_headers() as $name => $value) {
    $lines[] = bin2hex($name) . ' ' . bin2hex($value);
}
echo implode("\n", $lines);
