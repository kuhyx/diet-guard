#!/bin/bash
# Builds the public browser version into app/build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../app"
flutter build web --release --csp --no-web-resources-cdn --no-source-maps \
    --base-href "${SITE_BASE:-/apps/diet-guard/}" --dart-define=SITE_APP=true \
    -o build/site
