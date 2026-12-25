#!/usr/bin/env bash
set -e

export VERSION=$(grep '^version:' sitemarker/pubspec.yaml | awk '{print $2}' | cut -d '+' -f1)

docker push ghcr.io/aerocyber/sitemarker-web:latest
docker push "ghcr.io/aerocyber/sitemarker-web:$VERSION"