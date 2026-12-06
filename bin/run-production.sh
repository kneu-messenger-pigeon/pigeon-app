#!/usr/bin/env sh
set -e
[ -d ssl ] || [ -L ssl ] ||  mkdir ssl

docker compose pull --quiet
docker compose build --quiet
docker compose up -d --remove-orphans --timeout 180

echo ""
sleep 4

docker compose ps

export HEALTHCHECK_URI="/authorizer/healthcheck"
# The gateway re-resolves a recreated authorizer's new IP every 10 s (resolver valid=10s),
# so right after `up -d` it can still answer 502 for a few seconds: retry 502 and refused
# connections for up to ~20 s before calling the deploy failed.
CURL_RETRY="--retry 6 --retry-delay 3 --retry-connrefused"

HTTP_PORT=$(docker compose port gateway 80)
echo "Healthcheck authorizer via gateway with HTTP: $HTTP_PORT"
curl  --url "http://${HTTP_PORT:-unknown}${HEALTHCHECK_URI}" --fail -i --max-time 5 $CURL_RETRY && \
  echo "" && echo "Authorizer and gateway is up (http: ok)" || exit 1

HTTPS_PORT=$(docker compose port gateway 443)
echo "Healthcheck authorizer via gateway with HTTPS: $HTTPS_PORT"
curl  --url "https://${HTTPS_PORT:-unknown}${HEALTHCHECK_URI}" --fail -i --max-time 5 $CURL_RETRY --insecure && \
  echo "" && echo "Authorizer and gateway is up (https: ok)" || exit 1

echo "Healthcheck authorizer via gateway with Public URL: $PUBLIC_URL"
curl  --url "${PUBLIC_URL}${HEALTHCHECK_URI}" --fail -i --max-time 5 $CURL_RETRY && \
  echo "" && echo "Authorizer and gateway is up (public: ok)" || exit 1
