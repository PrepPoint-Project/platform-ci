# platform-ci

Shared CI/CD and server automation for Go + React + PostgreSQL projects. A project keeps only its own settings and calls into this repository; pipelines, server roles, monitoring and branch rules are written once here.

| Part | What it is |
|---|---|
| `.github/workflows/*.yml` | Reusable GitHub Actions workflows (`on: workflow_call`) |
| `ansible/roles/*` | Ansible roles that build and update the servers |
| `ansible/roles/monitoring` | Prometheus, Alertmanager, Grafana, Loki, Grafana Alloy and exporters, with generic alert rules and dashboards |
| `docs/ONBOARDING.md` | How to plug a new project in |

Version it with tags (`v1.0.0`) and a moving major tag (`v1`). Projects reference `@v1`, so a fix released as `v1.0.1` reaches every project, and a breaking change waits for `v2`.

## Toolchain choice

**GitHub Actions + Ansible + Docker**, no Jenkins.

- **GitHub Actions** is next to the code, needs no server of its own, and has Environments with required reviewers and secrets. Those give the approval gates (production, release sign-off) and per-environment credentials for free. Reusable workflows make one pipeline definition serve many repositories.
- **Jenkins** would need its own always-on, patched and backed-up server, plus plugins and credentials management. That is a second system to run for a one-VPS setup, with nothing gained.
- **Ansible** configures plain VPSs over SSH without an agent, and is idempotent: running it again changes only what drifted. A dry run (`--check --diff`) shows a plan before every production change.
- **Docker** packages the Go service as one immutable image (built once, deployed by digest). It also runs PostgreSQL, Redis and the monitoring stack with pinned versions.

## Reusable workflows

| Workflow | Purpose |
|---|---|
| `go-ci.yml` | `go mod tidy` check, gofmt, vet, race-enabled tests with coverage, golangci-lint, govulncheck |
| `node-ci.yml` | `npm ci`, type-check, tests, build, `npm audit`, uploads the bundle as an artifact |
| `container-image.yml` | Buildx build with cache, version stamping, SBOM + provenance, Trivy scan, push to ghcr.io; outputs the digest |
| `ansible.yml` | Runs a playbook against an environment (dry run or apply), with SSH key, vault password and a per-environment lock |
| `verify.yml` | Runs a project script against a deployed URL (staging regression, production PVT) |
| `branch-policy.yml` | Enforces `Feature-<id>` → `release-<id>` → `main` |
| `release-promote.yml` | After production PVT and a human sign-off, merges `release-<id>` into `main` and tags `v<id>` |
| `self-test.yml` | Lints this repository (actionlint, yamllint, ansible-lint, syntax check) |

## Ansible roles

| Role | Does |
|---|---|
| `base` | Packages, time zone, deploy user, SSH hardening, firewall (ufw), fail2ban, daily security updates, journald limits, sysctl, swap, OS-update metrics |
| `os_patch` | Full package upgrade, reboot if required, waits for containers to be healthy |
| `docker` | Docker Engine + Compose from Docker's repository, log rotation, shared `platform` network, weekly prune |
| `golang` | Optional Go toolchain on the host (off by default; services build in CI) |
| `postgres` | PostgreSQL container, tuned settings, per-app databases and logins, monitoring login, daily `pg_dump` with retention and a freshness metric |
| `redis` | Redis container with password, AOF persistence, memory cap |
| `nginx` | Edge web server and load balancer: sites, upstreams, Let's Encrypt (issue + renew), JSON access logs, `stub_status`, per-IP rate limit, security headers |
| `app_service` | Zero-downtime rolling deploy of a container service across N replicas behind an nginx upstream, with automatic rollback |
| `static_site` | Atomic front-end release (release folders + `current` symlink), instant rollback |
| `monitoring` | The full observability stack (see below) |

## Monitoring stack

```
 containers ──stdout──┐                         ┌──> Grafana (dashboards, explore)
 nginx JSON logs ─────┼──> Grafana Alloy ──> Loki ┘          ▲
 systemd journal ─────┘                                       │
 API /metrics, exporters ──────────> Prometheus ──rules──> Alertmanager ──> e-mail / webhook
 (node, cAdvisor, postgres, redis, nginx, blackbox)
```

- **Metrics:** Prometheus scrapes each app replica found by file-based discovery (written by `app_service` on deploy), plus the exporters. Recording and alert rules live in `files/rules` (platform) and the project's own rules folder.
- **Logs:** services log one JSON object per line to stdout. Alloy adds a few labels (`env`, `host`, `service`, `container`, `level`, `job`) and ships the lines to Loki. Request IDs stay in the line; Grafana turns them into links to every log line of the same request.
- **Alerts:** grouped and de-duplicated by Alertmanager. A `Watchdog` alert always fires so you can check that the pipeline works.
- **Access:** nothing listens publicly except nginx. Grafana is published as an nginx site (its own sub-domain); Prometheus, Alertmanager and Loki are reachable through an SSH tunnel only.

## Pinned versions

Image tags for the monitoring stack are in `ansible/roles/monitoring/defaults/main.yml` (`monitoring_versions`). Data store versions are `postgres_version` and `redis_version`, and the Go toolchain is `golang_version`. Projects override any of them in their `versions.yml`. Third-party GitHub Actions are pinned to major versions. For higher assurance pin them to commit SHAs: the March 2026 trivy-action incident rewrote old tags.
