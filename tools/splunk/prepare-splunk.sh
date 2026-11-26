#!/usr/bin/env bash
# Prepares Splunk for the collector, through the management REST API (port 8089): enables HEC,
# creates the events index "cursor", the metrics index "cursor_metrics", and a HEC token
# limited to these two indexes. Prints the token: it is SPLUNK_HEC_TOKEN.
# Usage: SPLUNK_MGMT=https://splunk.internal:8089 SPLUNK_ADMIN=admin bash prepare-splunk.sh
#        (the password is asked). -k: port 8089 often has a self-signed certificate;
#        replace it with --cacert <your CA> if you have one.
set -euo pipefail
: "${SPLUNK_MGMT:?SPLUNK_MGMT, for example https://splunk.internal:8089}"
: "${SPLUNK_ADMIN:=admin}"
read -r -s -p "Password for $SPLUNK_ADMIN: " PW; echo
# The credentials go to curl through its standard input (-K -): they do not show in "ps".
# In this format, "\" and the double quote must be preceded by a "\".
CRED=${PW//\\/\\\\}; CRED=${CRED//\"/\\\"}
api() { printf 'user = "%s:%s"\n' "$SPLUNK_ADMIN" "$CRED" | curl -sS -k -K - "$@" -d output_mode=json; }

api "$SPLUNK_MGMT/servicesNS/nobody/splunk_httpinput/data/inputs/http/http" -d disabled=0 >/dev/null
api "$SPLUNK_MGMT/services/data/indexes" -d name=cursor >/dev/null
api "$SPLUNK_MGMT/services/data/indexes" -d name=cursor_metrics -d datatype=metric >/dev/null
api "$SPLUNK_MGMT/servicesNS/nobody/splunk_httpinput/data/inputs/http" \
  -d name=cursor-otel -d index=cursor -d indexes=cursor,cursor_metrics |
  sed -n 's/.*"token":"\([^"]*\)".*/SPLUNK_HEC_TOKEN=\1/p'
