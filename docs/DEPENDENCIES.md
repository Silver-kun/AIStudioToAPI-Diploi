# Dependencies

Complete inventory of everything AIStudioToAPI needs to run, where each piece comes from, and the exact command that installs it.

Read this if you are debugging a broken install, hardening the image, or porting to a platform other than Diploi.

---

## 0. Which of these do you actually have to install?

| How you run it | What you install |
|---|---|
| **Diploi** (this component) | Nothing. Everything below is inside the pulled image. |
| **Docker / Docker Compose** | Nothing but Docker. Same image. |
| **From source** | Everything in sections 2, 3 and 4. |

The pinned image is `ghcr.io/ibuhub/aistudio-to-api:v1.3.5` — multi-arch, `linux/amd64` and `linux/arm64`. Diploi builds on arm64 runners, which is why arm64 support matters here.

Verify the pin before trusting it:

```bash
docker manifest inspect ghcr.io/ibuhub/aistudio-to-api:v1.3.5 \
  | grep -E '"architecture"|"os"'
# expect: amd64 and arm64, both linux
```

---

## 1. Host requirements

| | Minimum | Recommended |
|---|---|---|
| CPU | 1 vCPU | 2 vCPU |
| RAM | 1.5 GB | 2 GB (+ ~250 MB per extra `MAX_CONTEXTS`) |
| Disk | 4 GB | 6 GB |
| `/dev/shm` | 256 MB | 512 MB – 1 GB |
| Architecture | `x86_64` or `aarch64` | either |
| Kernel | Linux (any modern) | — |

Disk is dominated by the image, not by your data. The bundled browser makes it large:

| | Size |
|---|---|
| Image, compressed (what you pull) | ~1.0 GB across 18 layers |
| Image, unpacked on disk | ~2 GB (Camoufox alone is ~1.3 GB unpacked) |
| Persistent state (sessions + stats) | a few MB, growing slowly |

A Diploi deployment starts with 5 GB of disk, which fits this with room to spare — but do not size a node at 2 GB and expect it to work. Resizing later is possible and one-way (<https://docs.diploi.com/deploying/resize-disk>).

`/dev/shm` is not optional. Firefox allocates shared memory for its content processes and dies on Docker's 64 MB default. This component provisions 512 MiB via an in-memory `emptyDir`; `compose.yaml` sets `shm_size: 1gb`.

Outbound network access required:

| Host | Why |
|---|---|
| `aistudio.google.com` | the AI Studio Build app being driven |
| `generativelanguage.googleapis.com` | keep-alive / quota probe |
| `accounts.google.com`, `*.googleusercontent.com` | Google sign-in |
| `api.github.com` | version-check ping (disable with `CHECK_UPDATE=false`) |

If egress is filtered or the datacenter IP is flagged by Google, route through `HTTP_PROXY` / `HTTPS_PROXY`.

---

## 2. System packages

Installed by the upstream `Dockerfile` on top of `node:24-slim` (Debian). If you build your own image or run on bare metal, these are the exact packages.

```bash
apt-get update && apt-get install -y --no-install-recommends \
  ca-certificates curl unzip \
  libasound2 libatk-bridge2.0-0 libatk1.0-0 libatspi2.0-0 \
  libcups2 libdbus-1-3 libdrm2 libgbm1 libgtk-3-0 \
  libnspr4 libnss3 \
  libx11-6 libx11-xcb1 libxcb1 libxcomposite1 libxdamage1 \
  libxext6 libxfixes3 libxrandr2 libxss1 libxtst6 \
  xvfb x11vnc websockify
```

Grouped by purpose:

| Group | Packages | Needed for |
|---|---|---|
| Fetch/extract | `ca-certificates`, `curl`, `unzip` | downloading and unpacking the Camoufox archive |
| Firefox runtime | `libgtk-3-0`, `libnss3`, `libnspr4`, `libatk*`, `libcups2`, `libdbus-1-3`, `libdrm2`, `libgbm1`, `libasound2` | the browser will not start without these |
| X11 client libs | `libx11-6`, `libx11-xcb1`, `libxcb1`, `libxcomposite1`, `libxdamage1`, `libxext6`, `libxfixes3`, `libxrandr2`, `libxss1`, `libxtst6` | rendering into the virtual display |
| Virtual display | `xvfb` | headless X server the browser draws into |
| Remote view | `x11vnc` | serves that display as VNC on **:5901** |
| WS bridge | `websockify` | wraps VNC as a websocket on **:6080** for noVNC |

The last three only matter for the `/auth` login flow. Without them the API still serves traffic, but you cannot log a Google account in from the browser — you would have to generate `auth-N.json` elsewhere and upload it.

The line above targets Debian (what `node:24-slim` is built on). **On Ubuntu 24.04 / Debian 13 several packages were renamed with a `t64` suffix** during the 64-bit-time_t transition, and the Debian names fail with `Unable to locate package`. This variant is verified working on Ubuntu 24.04 arm64:

```bash
apt-get update && apt-get install -y --no-install-recommends \
  ca-certificates curl unzip \
  libasound2t64 libatk-bridge2.0-0t64 libatk1.0-0t64 libatspi2.0-0t64 \
  libcups2t64 libdbus-1-3 libdrm2 libgbm1 libgtk-3-0t64 \
  libnspr4 libnss3 \
  libx11-6 libx11-xcb1 libxcb1 libxcomposite1 libxdamage1 \
  libxext6 libxfixes3 libxrandr2 libxss1 libxtst6 \
  xvfb x11vnc websockify
```

Renamed: `libasound2`, `libatk-bridge2.0-0`, `libatk1.0-0`, `libatspi2.0-0`, `libcups2`, `libgtk-3-0`. The rest are unchanged.

To find what a Camoufox build is actually missing on your host:

```bash
ldd camoufox-linux/camoufox | grep 'not found'
```

Names like `libmozgtk.so`, `liblgpllibs.so` and `libmozsqlite3.so` appearing as "not found" are normal — those are Camoufox's own bundled libraries, resolved at runtime from its install directory rather than the system path. Only system libraries such as `libasound.so.2` are real failures.

---

## 3. Browser: Camoufox

Not Playwright's bundled Chromium — a hardened Firefox fork with anti-fingerprinting patches. Google's bot detection is the reason.

| | |
|---|---|
| Version | `135.0.1-beta.24` |
| Source | <https://github.com/daijro/camoufox/releases/tag/v135.0.1-beta.24> |
| Download size | **~707 MB** (arm64 zip; x86_64 is ~713 MB) |
| Path in image | `/app/camoufox-linux/camoufox` |
| Override | `CAMOUFOX_EXECUTABLE_PATH` (absolute or relative) |

Default install directory, by platform — the app derives this from `process.cwd()`:

| OS | Directory | Executable |
|---|---|---|
| Linux | `camoufox-linux/` | `camoufox` |
| Windows | `camoufox/` | `camoufox.exe` |
| macOS | `camoufox-macos/` | `Camoufox.app/Contents/MacOS/camoufox` |

**Automatic** — `npm run setup-auth` resolves the release through the GitHub API, downloads it, unzips it and marks it executable. This is the single command that pulls the largest dependency, and at ~700 MB it is also the slowest step of a from-source install.

**Manual**, if that download is slow or blocked:

```bash
# Linux x86_64
curl -L -o camoufox.zip \
  https://github.com/daijro/camoufox/releases/download/v135.0.1-beta.24/camoufox-135.0.1-beta.24-lin.x86_64.zip

# Linux aarch64
curl -L -o camoufox.zip \
  https://github.com/daijro/camoufox/releases/download/v135.0.1-beta.24/camoufox-135.0.1-beta.24-lin.arm64.zip

mkdir -p camoufox-linux
unzip -q camoufox.zip -d camoufox-linux
chmod +x camoufox-linux/camoufox
export CAMOUFOX_EXECUTABLE_PATH="$PWD/camoufox-linux/camoufox"
```

Pin a different build with `CAMOUFOX_VERSION=<version>` or bypass resolution entirely with `CAMOUFOX_URL=<direct zip url>`.

---

## 4. Node.js and npm packages

Runtime: **Node.js 24** (as shipped in `node:24-slim`). Node 20+ works from source; 24 is what the image is tested on. `package.json` declares no `engines` field.

### Production dependencies

| Package | Version | Role |
|---|---|---|
| `playwright` | `1.59.1` | drives Camoufox — **pinned exactly**, not a caret range |
| `express` | `^4.19.2` | HTTP server and routing |
| `ws` | `^8.17.0` | websocket channel to the injected in-page script |
| `axios` | `^1.13.2` | outbound HTTP, proxy-aware |
| `dotenv` | `^16.4.5` | loads `.env` |
| `express-session` | `^1.18.0` | web console sessions |
| `cookie-parser` | `^1.4.6` | cookie parsing |
| `basic-auth` | `^2.0.1` | console basic auth |
| `archiver` | `^7.0.1` | zips account bundles for download |
| `jszip` | `^3.10.1` | reads uploaded account bundles |
| `mime-types` | `^3.0.2` | content-type resolution for file endpoints |

`playwright` is pinned because it negotiates a wire protocol with a specific Camoufox build. Do not float it.

### Build-time / dev dependencies

Needed only to rebuild the web console. Absent from the production image — the upstream Dockerfile runs `npm prune --omit=dev` after building.

| Area | Packages |
|---|---|
| Frontend | `vue@^3.4.26`, `vue-router@^4.3.2`, `element-plus@^2.7.2`, `@vue/shared` |
| Bundler | `vite@^5.4.8`, `@vitejs/plugin-vue@^5.1.0` |
| Styles | `less@^4.4.2`, `less-plugin-clean-css@^1.6.0` |
| Lint | `eslint@^8.57.1` + `eslint-plugin-vue`, `eslint-plugin-jsonc`, `eslint-plugin-prettier`, `eslint-config-prettier`, `eslint-plugin-sort-keys-fix`, `vue-eslint-parser`, `@babel/eslint-parser`, `@babel/core` |
| Styles lint | `stylelint@^16.26.1` + `stylelint-config-standard`, `stylelint-config-standard-less`, `stylelint-less`, `stylelint-order` |
| Format | `prettier@^3.7.4` |
| Hooks | `husky@^8.0.3`, `lint-staged@^14.0.0` |
| Dev runner | `nodemon@^3.1.0`, `concurrently@^9.2.1`, `cross-env@^7.0.3` |

Install command:

```bash
npm install --no-audit --no-fund --ignore-scripts
```

> **`npm ci` does not work here.** The upstream repository ships **no
> `package-lock.json`**, and `npm ci` requires one — it exits with an error.
> Use `npm install`, which is also what upstream's own Dockerfile runs.
> `--ignore-scripts` skips the Husky `prepare` hook, which fails outside a git
> checkout with hooks configured.
>
> The practical consequence: **from-source installs are not reproducible.**
> Every caret range in the table above resolves to whatever is newest that day.
> If you need a pinned build, use the published image instead — it is the only
> reproducible artifact this project offers.

Measured on a clean install: **607 packages, 248 MB** in `node_modules`.

---

## 5. Persistent state

Three paths, all resolved relative to the process working directory (`/app` in the image).

| Path | Contents | Lose it and… |
|---|---|---|
| `configs/auth/auth-N.json` | Playwright storage state — cookies + localStorage for one Google account | you redo the VNC login |
| `data/usage-stats.jsonl` | per-request usage statistics | you lose history only |
| `proxylist.txt`, `proxy_mapping.json` | sticky per-account proxy assignment (optional) | proxy stickiness resets |

`configs/models.json` also lives under the working directory but ships inside the image; override it only if you want to change the advertised model list.

**There is no environment-variable fallback for authentication.** Auth is file-based, full stop. That is why this component declares a persistent volume — see `storage:` in `diploi.yaml` and the `subPath` mounts in `.diploi/helm/app.yaml`.

Treat `auth-N.json` as a credential. It is a live Google session; anyone holding it is signed in as that account. Never commit one — `.gitignore` blocks `auth-*.json`, `configs/auth/` and `auth/`.

---

## 6. Ports

| Port | Binds to | Publish it? | Purpose |
|---|---|---|---|
| **7860** | `0.0.0.0` | **yes** | REST APIs, web console, and the `/vnc` websocket upgrade |
| 9998 | `0.0.0.0` | **never** | internal websocket to the browser page (fixed; `WS_PORT` is deprecated) |
| 6080 | `0.0.0.0` | **never** | websockify; reached only through the `/vnc` proxy on 7860 |
| 5901 | `0.0.0.0` | **never** | x11vnc serving the Xvfb display |

Only 7860 needs an ingress. That is what makes a single Diploi host sufficient.

> **These three bind every interface, not loopback.** Verified on a running instance:
> `LISTEN 0.0.0.0:9998` and `LISTEN 0.0.0.0:7860`. Worse, x11vnc is spawned with
> `-nopw` — **no VNC password** — so anyone who can reach 5901 or 6080 can drive
> the logged-in browser and take over the Google session.
>
> Under Docker and Kubernetes this is contained, because only 7860 is published
> and the pod network is not routable — the component's Helm template exposes a
> single `containerPort: 7860`, and `compose.yaml` maps only `7860:7860`. The
> risk is real if you run from source on a host with a public IP and no
> firewall. In that case bind the service to loopback and put a reverse proxy
> in front, or firewall 5901/6080/9998 explicitly.

---

## 7. Version pins in this repo

| Pin | Where | How to change |
|---|---|---|
| Upstream app `v1.3.5` | `ARG UPSTREAM_VERSION` in `Dockerfile` and `Dockerfile.dev`; `image:` in `compose.yaml` | bump all three together |
| Base component `#v1.0.0` | `package:` in `examples/project/diploi.yaml` | consumers pin their own |
| Camoufox `135.0.1-beta.24` | inside the upstream image | changes only when upstream changes it |
| Playwright `1.59.1` | upstream `package.json` | do not override |

---

## 8. Links

- Upstream project — <https://github.com/iBUHub/AIStudioToAPI>
- Upstream image — <https://github.com/iBUHub/AIStudioToAPI/pkgs/container/aistudio-to-api>
- Camoufox releases — <https://github.com/daijro/camoufox/releases>
- Playwright — <https://playwright.dev>
- Diploi `diploi.yaml` reference — <https://docs.diploi.com/reference/diploi-yaml>
