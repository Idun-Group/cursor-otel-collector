# Cursor OpenTelemetry export to your own collector

Ready-to-use configurations to receive [Cursor's OpenTelemetry Export](https://cursor.com/docs/enterprise/opentelemetry-export) (Cursor Enterprise) in a collector you run, so the data stays on your infrastructure.

There is no code of ours here. The collector is the official image, [`otel/opentelemetry-collector-contrib`](https://hub.docker.com/r/otel/opentelemetry-collector-contrib), unchanged; this repository only holds its configuration, plus a few shell helpers you can read in a minute. Every file was run end to end before publication, with traffic built from Cursor's [Wire Reference](https://cursor.com/docs/enterprise/opentelemetry-export/wire).

```
Cursor's servers ──HTTPS, OTLP, Bearer token──▶ reverse proxy ──▶ OpenTelemetry Collector ──▶ JSON Lines files
  (27 fixed IPs)                                (TLS, Cursor IPs)  (token, block list)       └─▶ your tools (optional)
```

## What is in it

| Folder | What | When |
| --- | --- | --- |
| [`compose/`](compose) | `docker-compose.yml`, `config.yaml`, `.env.example`, `verify.sh` | A collector on a Linux VM with Docker Compose. Start here. |
| [`proxy/`](proxy) | nginx or Caddy in front of the collector: TLS, Cursor's 27 source IPs, 64 MiB bodies | Always, on a VM: Cursor connects from the internet. |
| [`kubernetes/`](kubernetes) | Values for the official Helm chart, the volume, the secrets, a reader pod, `verify-k8s.sh` | Your services run on Kubernetes. |
| [`tools/`](tools) | One extra collector file per tool: Grafana (Loki, Prometheus, Mimir), Datadog (exporter or Agent), Elastic, Splunk, ClickHouse, S3 | Your teams already read logs and metrics there. |

## Quick start, on a VM

1. Put the files of `compose/` in one folder on the VM, for example `~/cursor-otel`.
2. Write a token into `.env`:

   ```bash
   cp .env.example .env && chmod 600 .env &&
     sed -i.bak '/^CURSOR_OTLP_TOKEN=$/d' .env && rm .env.bak &&
     printf 'CURSOR_OTLP_TOKEN=%s\n' "$(openssl rand -hex 32)" >>.env
   ```

3. Start the collector and check it:

   ```bash
   sudo docker compose up -d
   bash verify.sh
   ```

4. Put the files of `proxy/` in the same folder (keep the `nginx/` or `caddy/` subfolder), replace `otel.example.com` with your name, put your certificate in `tls/`, run `bash make-allowlist.sh`, add the proxy's Compose file to `COMPOSE_FILE` in `.env` (see `.env.example`), then `sudo docker compose up -d`.
5. In Cursor, **Team Settings > OpenTelemetry Export > Create destination**: base URL `https://<your name>` (no `/v1`, no port), header `Authorization: Bearer <token>`. Test the connection, enable it, then turn on **Allow conversation content export** and **Conversation content** if you want the text of requests and responses.

Each file explains itself in its comments. A tool from `tools/` goes into the same folder, and its Compose file into `COMPOSE_FILE`.

## Good to know

- **No `batch` processor.** It acknowledges Cursor before the data is written: with a full disk, Cursor got `200` and the data was lost. Without it, `200` means written, and errors go back to Cursor, which replays logs (not metrics) for about 7 days.
- **Block list.** `BLOCKED_EMAILS` drops everything from the addresses you list, before anything is written or forwarded.
- **Duplicates.** Cursor delivers logs at least once: remove duplicates on `cursor.event.id` when reading.
- **No history.** The export starts when the destination is enabled. Past usage and cost come from Cursor's [Admin API](https://cursor.com/docs/account/teams/admin-api).

## Tested with

Collector `otel/opentelemetry-collector-contrib` 0.166.0, Docker Engine 29 and Compose 5 on Linux, nginx 1.30, Caddy 2.11, Kubernetes 1.37 with the `opentelemetry-collector` chart 0.183.2 and ingress-nginx 1.15.1, Loki and Prometheus (grafana/otel-lgtm), Elasticsearch and Kibana 9.5, Splunk Enterprise 10.4, ClickHouse 26.9, MinIO. Datadog was tested against a local stand-in for its intake. Not tested: a load balancer in front of the proxy, AWS S3 itself, Mimir, and the exact request Cursor sends on **Test connection**.

## License

[Apache 2.0](LICENSE). Maintained by [Idun Group](https://idun-group.com).
