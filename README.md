# UPYOG Quickstart

[![Quickstart](https://github.com/ManyaJainrkm/upyog-quickstart/actions/workflows/quickstart.yml/badge.svg)](https://github.com/ManyaJainrkm/upyog-quickstart/actions/workflows/quickstart.yml)

[UPYOG](https://upyog.niua.org) is the open-source platform from India's National Institute of Urban Affairs (NIUA) that cities use to run services such as grievances, property tax and licences. It is a large set of Java microservices built on eGov's DIGIT.

This repository starts its grievance module (PGR) on one machine with one command, using NIUA's published images. CI builds a fresh cluster on every push, takes a grievance from filed to closed through the API, then files another through the web app in a real browser.

![A citizen's complaints in the web app: one open, one closed](docs/my-complaints.png)

## Run it

You need Docker with about 6 GB of memory, plus [k3d](https://k3d.io), kubectl, Helm and jq.

```bash
./quickstart.sh up
```

```bash
./quickstart.sh test
```

Then open http://localhost:8080. `up` prints the demo staff logins. Citizens can use any 10-digit mobile number with the one-time password `123456`.

`./quickstart.sh down` removes the cluster and its data.

UPYOG publishes amd64 images only. On an Apple Silicon Mac they run under emulation, which I have not tested. The tested setup is Linux on amd64.

## What runs

```mermaid
flowchart LR
  B[Browser] --> T[Traefik] --> G[gateway]
  T --> UI[upyog-ui]
  G --> U[egov-user] & P[pgr-services] & A[egov-accesscontrol]
  P --> W[egov-workflow-v2] & I[egov-idgen] & M[egov-mdms-service]
  U --> E[egov-enc-service]
  P & W -- write events --> K[(Kafka)] --> PS[egov-persister] --> DB[(PostgreSQL)]
```

Services publish writes to Kafka and the persister saves them, so a change is visible a moment after the API answers. The tests wait for the saved state instead of trusting the response.

## How it works

- **One template, one list.** [`chart/values.yaml`](chart/values.yaml) lists each service with its image, what it waits for and its settings. [`chart/templates/services.yaml`](chart/templates/services.yaml) turns that list into deployments.
- **Pinned inputs.** Image tags and the master data commits are fixed, so a run is repeatable.
- **Start order.** Each service waits for what it needs and runs its database migrations first.
- **No stored secrets.** Passwords and encryption keys are generated on install.
- **Early failure.** `up` reports progress and stops with the service's own log if a pod keeps crashing.

## Background

I worked on UPYOG deployments during my internship at NIUA, where I set up a local quickstart from the platform's Helm charts. I rebuilt it here from scratch in December 2026. These problems in the older setup shaped the design:

| Problem | Here |
| --- | --- |
| Ingress used an API removed in Kubernetes 1.22 | `networking.k8s.io/v1` |
| Master data was cloned over SSH and needed a private key | Public HTTPS download at a fixed commit |
| Services were killed for memory and restarted endlessly | Bounded Java heaps and a memory check before starting |
| The bundled nginx ingress was too old for current clusters | The Traefik that ships with k3s |

## Upstream fixes

Getting this running turned up four bugs in UPYOG. The fixes are on branches of my forks, each one commit:

| Bug | Fix |
| --- | --- |
| Workflow search caches an empty result, so a workflow created just after stays invisible | [`fix/workflow-empty-search-cache`](https://github.com/ManyaJainrkm/UPYOG-NIUA/tree/fix/workflow-empty-search-cache) |
| The gateway sends `Transfer-Encoding` twice, and Traefik answers 500 | [`fix/gateway-duplicate-transfer-encoding`](https://github.com/ManyaJainrkm/UPYOG-NIUA/tree/fix/gateway-duplicate-transfer-encoding) |
| HRMS crashes the first time it starts on a new database | [`fix/hrms-first-start`](https://github.com/ManyaJainrkm/UPYOG-NIUA/tree/fix/hrms-first-start) |
| The Helm charts use an Ingress API removed in Kubernetes 1.22 | [`fix/ingress-networking-v1`](https://github.com/ManyaJainrkm/UPYOG-DevOps/tree/fix/ingress-networking-v1) |

The images here do not have these fixes yet, so the chart works around the first two, and HRMS restarts once on first install.

## Limits

- Grievances only. The web app's menus also list services such as property tax and licences, but those are not running.
- The map step of the complaint form needs a Google Maps key. Skip it.
- File uploads are off, because there is no file store.
- For local use only: one replica of everything, a fixed citizen password and no TLS. It listens on localhost.
- `egov-user` is pinned one release back, because citizen signup fails in the newest image. That older build has a login weakness NIUA has since fixed, so do not expose this to a network.

## Credits

UPYOG is by [NIUA](https://github.com/niua-org) and builds on [DIGIT](https://github.com/egovernments) by eGov Foundation. Their images, master data and labels are downloaded when you run this and stay under their own terms. The chart, scripts and tests here are MIT licensed. This is a personal project, not an official NIUA release.
