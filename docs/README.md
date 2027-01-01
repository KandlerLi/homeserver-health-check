# Homeserver reachability check

A Route53 health check + CloudWatch alarm + SNS email alert: checks
`http://jkandler.de/` (the bare apex — dyndns's home-network-managed
DNS record, not `www.jkandler.de`) every 30 seconds from AWS's global
network, and emails `alert_email` if it stops responding (and again when
it recovers).

## Why this exists, and why it's this small

This is deliberately the *only* piece of monitoring that runs in AWS. The
rest (host and container health, per-service probes, certificate expiry,
backups, logs) runs on the homeserver itself: Prometheus with its exporters
and Loki on the host, Grafana and Alertmanager in k3s (`home-infra`'s
`monitoring` role, `k3s-apps`). Running that in AWS would have real ongoing
cost for something hardware already paid for does for free. But monitoring
that lives entirely on the homeserver can't tell you the homeserver itself
is unreachable. This is that one external, independent check — small,
cheap (~$0.75/month), and specifically placed outside the thing it's
watching.

## Why the bare apex, not `www.jkandler.de`

`www.jkandler.de` is served by CloudFront/S3 — entirely AWS-hosted,
independent of the home network. Checking it would test AWS's own
reachability, not the homeserver's. `jkandler.de` (bare) is the
DynDNS-managed record pointing at the home IP; checking it, and getting a
response at all (even the 301 redirect to HTTPS that Traefik serves on
port 80), confirms the home network, DynDNS record, and Traefik are all
actually working end-to-end.

## Timing and what it doesn't cover

Each Route53 checker marks the endpoint unhealthy after 3 failed requests
30 s apart; `HealthCheckStatus` drops to 0 once fewer than about 18% of the
checkers report it healthy. The alarm fires on the first minute whose
minimum is 0, so the email arrives roughly 2-3 minutes into an outage, and
outages shorter than that may not alert at all. A 2xx or 3xx within the
timeout counts as healthy, so Traefik's redirect is enough: a single broken
service behind it or a bad TLS certificate doesn't trip this check. Both are
covered by the homeserver's own blackbox probes. A lost forwarding of port 443
alone, with port 80 still working, doesn't trip it either.

## Why plain HTTP

Route53 bills HTTPS as an optional feature: $2/month for an endpoint outside
AWS, on top of $0.75 for the check itself. Port 80 reaches the same Traefik
over the same DNS record and port forwarding, so it
shows the same home network, DNS and Traefik outages.
A TCP check costs the same as HTTP but only proves that the port accepts
connections, not that Traefik answers.

## Why us-east-1, and why the topic is unencrypted

Route53 health checks publish their CloudWatch metrics only in
`us-east-1`, wherever the checked endpoint is, so this whole root runs
there.

The SNS topic has no encryption at rest (trivy AWS-0095, suppressed
in `main.tf`). CloudWatch alarms can't publish to a topic encrypted with the
AWS managed key, so encrypting it takes a customer managed key at $1/month or
more. Its messages only say that a public hostname is down or up again, and
they leave as plain email anyway.

## `alert_email` has no default

Like every variable here, it has no default in `variables.tf`; its value is
committed in `terraform.tfvars`, the single source for CI and local runs
alike (since 2026-09-23). The repo is public, so the address is too; it was
already in `repo-infra`'s public history, which used to set it as an
`ALERT_EMAIL` Actions variable.

## One manual step nothing can automate

SNS email subscriptions require clicking a confirmation link AWS sends to
`alert_email` after the first apply. No notification is delivered until
that's confirmed — this is an SNS platform requirement, not something
Terraform can skip.

## Prerequisites

- Terraform 1.10 or newer
- The `jkandler-terraform-state` S3 backend bucket
- AWS credentials with permission to manage Route53 health checks,
  CloudWatch alarms, and SNS when bootstrapping or recovering outside
  GitHub Actions

## Deploy

```bash
terraform init
terraform plan
terraform apply
```

The S3 backend uses `homeserver-health-check/terraform.tfstate` and
native S3 lock files.

## Runner

GitHub-hosted (`ubuntu-latest`), through `gha-common`'s reusable workflows
since its v2.0.0: nothing here needs the home network.

## Local validation

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
```
