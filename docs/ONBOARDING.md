# Adding a project to platform-ci

A project with a Go API and/or a static front end gets CI, four deploy pipelines (backend build, backend infra, frontend build, frontend infra), branch rules and monitoring by adding a few files. The Test Platform repository is the reference implementation; copy from it.

## 1. Files in the project

```
.github/workflows/
  branch-policy.yml           calls branch-policy.yml
  backend-ci.yml              calls go-ci.yml + container-image.yml (push: false)
  frontend-ci.yml             calls node-ci.yml
  backend-build-deploy.yml    build image → staging → regression → production → PVT
  backend-infra.yml           base, os_patch, docker, golang, postgres, redis, lb, monitoring
  frontend-build-deploy.yml   build bundle → staging → production → PVT
  frontend-infra.yml          base, nginx sites, TLS
  release-promote.yml         release-<id> → main after sign-off
.github/rulesets/*.json       branch protection, imported once with gh api
deploy/
  versions.yml                pinned toolchain and server versions
  ansible/ansible.cfg, requirements.yml
  ansible/playbooks/          group_vars/all.yml (project settings) + 5 playbooks
  ansible/inventories/<env>/  hosts.yml + group_vars/all/{main.yml, vault.yml}
  monitoring/rules/           project alert rules
  monitoring/dashboards/      project dashboards
qa/pvt.mjs                    read-only production verification tests
```

Replace `OWNER` in the `uses:` lines with your GitHub user or organisation:

```bash
grep -rl 'OWNER/platform-ci' .github | xargs sed -i 's#OWNER/platform-ci#your-name/platform-ci#g'
```

## 2. The application contract

The roles assume four things about a service:

1. **Health:** `GET /livez` returns 200 while the process runs; `GET /readyz` returns 200 only when the service can serve (dependencies reachable) and 503 while shutting down.
2. **Metrics:** `GET /metrics` in Prometheus format, optionally behind `Authorization: Bearer <token>`.
3. **Logs:** one JSON object per line on stdout, with `level`, `msg` and a `request_id` that honours an incoming `X-Request-ID`.
4. **Shutdown:** on SIGTERM it stops taking new requests and drains in-flight ones within `stop_timeout` (30 s).

## 3. GitHub settings (once per repository)

| Where | What |
|---|---|
| Environments | `staging`; `production` (required reviewers); `production-verify` (no reviewers, PVT secrets); `release-signoff` (required reviewers) |
| Environment secrets (staging, production) | `SSH_PRIVATE_KEY`, `SSH_KNOWN_HOSTS`, `ANSIBLE_VAULT_PASSWORD` |
| Environment variables | `BASE_URL` (e.g. `https://staging.example.com`) |
| Repository secrets | `RELEASE_BOT_TOKEN` (fine-grained PAT: contents + pull requests write). `PLATFORM_CI_TOKEN` only if platform-ci is private |
| Rulesets | `gh api repos/:owner/:repo/rulesets --method POST --input .github/rulesets/<file>.json` for each file |
| Actions → General | "Allow GitHub Actions to create and approve pull requests" off; workflow permissions "Read repository contents" |

If platform-ci is private, also open its Settings → Actions → General → Access, and allow repositories of the same owner.

## 4. A new server

1. Create an Ubuntu 24.04 VPS with your SSH key for `root`. Point the DNS records at it.
2. Put its address in `deploy/ansible/inventories/<env>/hosts.yml`.
3. Add the host key to the environment secret `SSH_KNOWN_HOSTS` (`ssh-keyscan -t ed25519 <ip>`).
4. Run **backend infra** with `bootstrap: true` once (creates the `deploy` user, then hardens SSH so root can no longer log in).
5. Run **backend infra** (all components), then **frontend infra**.
6. Deploy: push a release branch, or run the build-deploy workflows by hand.
