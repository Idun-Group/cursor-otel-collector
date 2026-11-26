#!/usr/bin/env bash
# Creates or updates the two collector Secrets from files: the token never appears on
# a command line (neither in the shell history nor in "ps").
#
# First run: creates cursor-otel.env (mode 600) with a new token, then stops.
#   Read the token there to enter it in Cursor, and fill in BLOCKED_EMAILS if needed.
# Second run: creates the cursor-otel Secret (from cursor-otel.env) and cursor-otel-tls
#   (from fullchain.pem and privkey.pem, the certificate of your domain name).
# After any change to cursor-otel.env: run this script again, then
#   kubectl -n cursor-otel rollout restart deployment cursor-otel-opentelemetry-collector
set -euo pipefail
umask 077
NS=cursor-otel

if [ ! -f cursor-otel.env ]; then
  # printf is a shell builtin: the token goes through no visible process.
  printf '%s\n' \
    "# Token expected in \"Authorization: Bearer <token>\", the same as in Cursor." \
    "CURSOR_OTLP_TOKEN=$(openssl rand -hex 32)" \
    "# Rotation: add CURSOR_OTLP_TOKEN_NEXT=<new token> here for the time of the switch." \
    "# Block list: addresses separated by commas, semicolons or spaces." \
    "# No double quotes (the collector would not start)." \
    "BLOCKED_EMAILS=" \
    "# Retention of the renamed files, in days (0: never deleted)." \
    "RETENTION_DAYS=90" >cursor-otel.env
  echo "cursor-otel.env created (600). Fill in BLOCKED_EMAILS if needed, then run this script again."
  exit 0
fi

# A double quote in BLOCKED_EMAILS stops the collector from starting: refuse it here,
# before touching the cluster (with Recreate, the old pod would already be stopped).
if grep '^BLOCKED_EMAILS=' cursor-otel.env | grep -q '"'; then
  echo "Error: BLOCKED_EMAILS contains a double quote. Remove it from cursor-otel.env." >&2
  exit 1
fi

kubectl get namespace "$NS" >/dev/null 2>&1 || kubectl create namespace "$NS"
# --dry-run=client -o yaml | kubectl apply --server-side: creates the Secret, or updates it.
# --server-side: no copy of the Secret (token, TLS key) in the last-applied-configuration
# annotation, and a key removed from the file disappears from the Secret.
kubectl -n "$NS" create secret generic cursor-otel --from-env-file=cursor-otel.env \
  --dry-run=client -o yaml | kubectl apply --server-side -f -
kubectl -n "$NS" create secret tls cursor-otel-tls --cert=fullchain.pem --key=privkey.pem \
  --dry-run=client -o yaml | kubectl apply --server-side -f -
# Secrets created earlier by a "kubectl apply" without --server-side: --server-side still
# updates their last-applied-configuration annotation (a copy of the Secret). Remove it.
kubectl -n "$NS" annotate secret cursor-otel cursor-otel-tls \
  kubectl.kubernetes.io/last-applied-configuration- >/dev/null
