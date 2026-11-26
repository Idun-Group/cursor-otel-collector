#!/usr/bin/env bash
# Check the collector on Kubernetes, without Cursor, from an administrator's machine.
# The Ingress only accepts Cursor IPs: from your machine it returns 403, which is expected.
# So this script goes through "kubectl port-forward", straight to the collector.
# Needs: kubectl, curl, jq, and reader.yaml in this folder.
# One test record (test.otel@example.com) is written to the data.
set -euo pipefail
NS=cursor-otel
DEPLOY=deployment/cursor-otel-opentelemetry-collector
OTLP_PORT=${OTLP_PORT:-4318}     # local ports, change them if they are taken on your machine
HEALTH_PORT=${HEALTH_PORT:-13133}

kubectl -n "$NS" port-forward "$DEPLOY" "$OTLP_PORT:4318" "$HEALTH_PORT:13133" >/dev/null &
PF=$!
trap 'kill $PF 2>/dev/null; wait $PF 2>/dev/null; rm -f cursor-test.json' EXIT
for _ in $(seq 1 20); do curl -s -o /dev/null "http://127.0.0.1:$HEALTH_PORT/" && break; sleep 1; done

# 1. The collector is running: 200 and "Server available"
curl -sS -w '\n' "http://127.0.0.1:$HEALTH_PORT/"

# 2. Without a token, the request is refused: 401
curl -sS -o /dev/null -w '%{http_code}\n' -X POST "http://127.0.0.1:$OTLP_PORT/v1/logs" \
  -H 'Content-Type: application/x-protobuf' --data-binary ''

# 3. A fake Cursor prompt, as OTLP JSON, with the token read from the Secret: 200.
#    The token goes through the standard input of curl (-K -): not shown, not in "ps".
NOW=$(date +%s)000000000
cat >cursor-test.json <<EOF
{"resourceLogs":[{"resource":{"attributes":[
  {"key":"service.name","value":{"stringValue":"cursor"}},
  {"key":"cursor.team.id","value":{"intValue":"1"}},
  {"key":"cursor.surface","value":{"stringValue":"cli"}},
  {"key":"cursor.entrypoint","value":{"stringValue":"cli"}},
  {"key":"cursor.user.id","value":{"intValue":"1"}},
  {"key":"cursor.user.account_id","value":{"stringValue":"user_test"}},
  {"key":"cursor.user.email","value":{"stringValue":"test.otel@example.com"}}]},
 "scopeLogs":[{"scope":{"name":"cursor.telemetry","version":"0.1.0"},
  "logRecords":[{"timeUnixNano":"$NOW","severityNumber":9,
   "eventName":"cursor.conversation.user_message",
   "body":{"stringValue":"Collector test: this prompt should appear in the output."},
   "attributes":[
    {"key":"cursor.event.id","value":{"stringValue":"customer-telemetry:v1:test-$NOW"}},
    {"key":"cursor.conversation.id","value":{"stringValue":"test-conversation"}},
    {"key":"cursor.conversation.provenance","value":{"stringValue":"server"}},
    {"key":"cursor.conversation.message.id","value":{"stringValue":"test-message"}},
    {"key":"cursor.conversation.content_truncated","value":{"boolValue":false}}]}]}]}]}
EOF
TOKEN=$(kubectl -n "$NS" get secret cursor-otel -o jsonpath='{.data.CURSOR_OTLP_TOKEN}' | base64 -d)
printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" |
  curl -sS -K - -w '\n%{http_code}\n' "http://127.0.0.1:$OTLP_PORT/v1/logs" \
    -H 'Content-Type: application/json' --data-binary @cursor-test.json
unset TOKEN

# 4. Read back the last 5 prompts written (email, surface, text) through the reader pod,
#    then remove it.
kubectl apply -f reader.yaml >/dev/null
kubectl -n "$NS" wait --for=condition=ready pod/cursor-otel-reader --timeout=120s >/dev/null
kubectl -n "$NS" exec cursor-otel-reader -- cat /data/cursor-logs.jsonl | jq -r '.resourceLogs[]
  | (.resource.attributes | map({(.key): .value.stringValue}) | add) as $r
  | .scopeLogs[].logRecords[]
  | select((.eventName // (.attributes[] | select(.key == "event.name") | .value.stringValue))
           == "cursor.conversation.user_message")
  | [$r["cursor.user.email"], $r["cursor.surface"], .body.stringValue] | @tsv' | tail -n 5
kubectl delete -f reader.yaml --wait=false >/dev/null
