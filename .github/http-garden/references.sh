#!/bin/sh
# Starts the reference servers of the HTTP Garden check on 127.0.0.1, ports 8081 to 8084, each at a recorded image.
# Run from anywhere; needs Docker. The images come from mirror.gcr.io, Google's mirror of Docker Hub.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
library=mirror.gcr.io/library

# Go net/http
docker run -d --name garden-go --network host -v "$here/go:/garden:ro" -w /garden -e GO111MODULE=off \
  "$library/golang@sha256:32e4116251cf38ec753a68834050bf4c973d3fd6678ffc02a0d932d1bcd4b0f3" go run main.go
# Node http (llhttp)
docker run -d --name garden-node --network host -v "$here/node:/garden:ro" \
  "$library/node@sha256:94e2ee3f505eff24c7ce2b866a6df9285f9652c42c9beefd1070ec3effc13e1f" node /garden/app.js
# nginx with njs
docker run -d --name garden-nginx --network host -v "$here/nginx:/garden:ro" \
  "$library/nginx@sha256:1881968aff6f7cdcc4b888c00a11f4ce241ad7ec957e0cb4a9e19e93a3ff87ea" nginx -c /garden/nginx.conf -g "daemon off;"
# Apache httpd with PHP
docker run -d --name garden-apache --network host -v "$here/apache:/garden:ro" \
  "$library/php@sha256:1811802e779f3f1926156ff8d1b299437cc161cd8272c2db0144bb79273fcff9" \
  sh -c 'cp /garden/garden.conf /etc/apache2/sites-enabled/000-default.conf && : > /etc/apache2/ports.conf && exec apache2-foreground'

for port in 8081 8082 8083 8084; do
  tries=0
  until curl -fs -o /dev/null "http://127.0.0.1:$port/"; do
    tries=$((tries + 1))
    if [ "$tries" -ge 180 ]; then
      for name in go node nginx apache; do docker logs "garden-$name" || true; done
      exit 1
    fi
    sleep 1
  done
done
