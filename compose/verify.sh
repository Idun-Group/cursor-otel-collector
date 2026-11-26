#!/usr/bin/env bash
# Check the collector without Cursor. Run it on the VM, in the folder of docker-compose.yml.
# Needs: curl and jq.
# One test record (test.otel@example.com) is written to the data, and forwarded to the
# tools connected to the collector, if any.

# The token, read from .env
TOKEN=$(grep '^CURSOR_OTLP_TOKEN=' .env | cut -d= -f2-)

# 1. The collector is running: 200 and "Server available"
curl -sS -w '\n' http://127.0.0.1:13133/

# 2. Without a token, the request is refused: 401
curl -sS -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:4318/v1/logs \
  -H 'Content-Type: application/x-protobuf' --data-binary ''

# 3. A fake Cursor prompt, as OTLP JSON, with the token: 200 and {"partialSuccess":{}}
#    The token goes through the standard input of curl (-K -): it does not show in "ps".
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
printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" |
  curl -sS -K - -w '\n%{http_code}\n' http://127.0.0.1:4318/v1/logs \
    -H 'Content-Type: application/json' --data-binary @cursor-test.json
rm cursor-test.json

# 4. Read the last 5 prompts written: email, surface, text. The 200 comes after the write.
#    data/ belongs to the collector user (10001): read it with sudo.
sudo jq -r '.resourceLogs[]
  | (.resource.attributes | map({(.key): .value.stringValue}) | add) as $r
  | .scopeLogs[].logRecords[]
  | select((.eventName // (.attributes[] | select(.key == "event.name") | .value.stringValue))
           == "cursor.conversation.user_message")
  | [$r["cursor.user.email"], $r["cursor.surface"], .body.stringValue] | @tsv' data/cursor-logs.jsonl | tail -n 5
