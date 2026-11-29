# On-demand backend prerequisites

This guide prepares the next backend milestone. The existing Rainier assets-only
Worker and 20 km preset remain unchanged. No dynamic Worker, Container, R2 bucket,
or water feature has been deployed by following the earlier static-endpoint guide.

The user subsequently confirmed Docker's three checks pass, Workers Paid is
enabled, and R2 shows its empty bucket overview. Prerequisites are complete.
The elevation-only implementation and first local test are now documented in
[the on-demand backend guide](../ondemand/README.md). R2 Data Catalog is not used.

## 1. Docker Desktop locally

The development machine was checked on September 16, 2026:

- Windows 10 Pro, 64-bit, build 19045.
- WSL 2.7.14 is installed; Ubuntu is already a WSL 2 distribution.
- Hardware virtualization is enabled and a hypervisor is present.
- Docker was not found on PATH or in either documented installation location.

There is no need to reinstall Ubuntu or reset WSL. Do not unregister the existing
distribution: that deletes its data.

Download the **Windows x86_64** installer from the
[official Docker installation guide](https://docs.docker.com/desktop/setup/install/windows-install/).
Choose the WSL 2 backend and Linux containers. Prefer per-user installation if the
installer offers it. Start Docker Desktop after installation, review its terms,
and wait for the engine to become ready. Personal use is eligible for Docker's
free offering; other use must meet its licensing terms.

Windows caveat: Docker lists build 19045 in its requirements but also limits
support to serviced Windows versions. Windows 10 general support ended on
October 14, 2025. Check Windows Update and your servicing/ESU status; do not assume
the build number alone guarantees support. A supported Windows 11 installation
is the cleaner long-term option. Do not downgrade Docker to bypass a compatibility
warning. See [Microsoft's Windows 10 status](https://learn.microsoft.com/en-us/windows/release-health/status-windows-10-22h2).

Open a fresh PowerShell window after installation and run:

```powershell
docker version
docker info --format '{{.OSType}}'
docker run --rm hello-world
```

Expected results: both Client and Server sections, `linux`, and the hello-world
success message. The last command downloads and runs Docker's test image; it does
not deploy to Cloudflare. If Docker is not recognized, reopen the terminal. If the
Client works but Server fails, check that Docker Desktop's engine is running.

Docker is for building/testing the GIS processor image. Once deployed, Cloudflare
runs that image; the development PC does not need to remain running for players.
Cloudflare's [Container setup guide](https://developers.cloudflare.com/containers/get-started/)
requires a working local Docker engine for its build workflow. Do not scaffold
the unrelated starter project from that guide into this repository.

## 2. Workers Paid before cloud deployment

Local development can proceed before upgrading. Activate this only when ready
to incur the subscription charge:

1. Sign in to the Cloudflare dashboard and select the account containing
   `copernicus-elevation-test`.
2. Open **Workers & Pages** and locate the account's plan/upgrade option. Select
   **Workers Paid**, not a domain's Pro/Business website plan.
3. Review the current price and usage terms, then complete checkout yourself.
   If the dashboard differs, share the visible menu labels or a screenshot with
   billing details hidden rather than selecting a similarly named product.

As checked September 16, 2026, Workers Paid has a **$5 USD/month minimum**, not a
$5 maximum. It is separate from website plans. See
[Workers pricing](https://developers.cloudflare.com/workers/platform/pricing/).
[Containers require Workers Paid](https://developers.cloudflare.com/containers/)
and have included usage plus additional CPU, memory, disk, and network charges;
review [Container pricing](https://developers.cloudflare.com/containers/platform/pricing/).
Do not assume that an idle-but-running container is free.

Before deployment, the implementation needs authenticated preparation requests,
small concurrency limits, job deadlines, container sleep settings, storage quotas,
and bounded retries. Usage monitoring or alerts alone are not a hard spending cap.
We will choose explicit resource limits before provisioning or deploying.

## 3. Enable R2 when ready

In the same account, open **Storage & databases > R2 > Overview** and complete the
R2 subscription checkout if prompted. R2 has a free monthly allowance and charges
for usage beyond it; it is not unlimited free storage. See
[R2 setup](https://developers.cloudflare.com/r2/get-started/) and
[R2 pricing](https://developers.cloudflare.com/r2/pricing/).

Stop after account activation for now. Bucket names and bindings will be defined
with the backend configuration. No public bucket, custom domain, or manually
created broad API token is needed at this stage. Keep R2 storage private; the
Worker will expose only validated terrain responses. Never put R2 credentials in
ReplicatedStorage or share passwords, payment details, or API tokens in chat.

## Next checkpoint

Report whether Docker's three verification commands succeed and whether Workers
Paid/R2 are enabled, or whether you prefer to postpone billing until deployment.

The first implementation checkpoint is elevation-only: a cold coordinate request
creates one durable preparation job; matching requests share that job; a ready
snapshot can be reused without fetching elevation again. `Auto` prefers suitable
USGS coverage and falls back to Copernicus for the whole region, while explicit
provider selection fails visibly. Test restart recovery, incomplete publication,
timeouts, cancellation, cache identity, and unchanged Rainier delivery before
adding the optional water layer and walkable blue triangles.

An isolated Python environment was prepared at `tmp/terrain-venv` with Rasterio
1.4.4 and NumPy 2.3.3 for upcoming local GIS tests. This is development preparation,
not a deployed service. The new processor image declares its dependencies in
`../ondemand/processor/requirements.txt`.
