# Running locally

Three ways to run the same application outside Diploi, cheapest first. Use these to test before deploying, or to generate session files you then upload to a Diploi deployment.

| Method | Setup | Camoufox download | Best for |
|---|---|---|---|
| [Docker Compose](#1-docker-compose) | 2 commands | none — baked into the image | almost everyone |
| [`docker run`](#2-docker-run) | 1 command | none | a quick throwaway |
| [From source](#3-from-source) | ~5 commands | ~707 MB, automatic | development, or generating auth files |

---

## 1. Docker Compose

Requires Docker with the Compose plugin. Nothing else.

```bash
git clone https://github.com/Silver-kun/AIStudioToAPI-Diploi.git
cd AIStudioToAPI-Diploi

cp .env.example .env
$EDITOR .env        # set API_KEYS and WEB_CONSOLE_PASSWORD

docker compose up -d
```

That is the whole install. The image carries Node 24, every npm dependency, Camoufox 135 and the Xvfb/x11vnc/websockify stack — ~1.0 GB pulled once, ~2 GB unpacked. The browser is most of it.

```bash
docker compose logs -f              # watch startup
curl -s http://localhost:7860/health
open http://localhost:7860          # console; log in, then go to /auth
```

Sessions and stats land in `./auth/` and `./data/` next to the compose file. Both are git-ignored. Back up `./auth/` — it is what you would otherwise have to recreate by hand.

```bash
docker compose down                 # stop, keep data
docker compose down -v              # stop, drop volumes (./auth survives — it is a bind mount)
docker compose pull && docker compose up -d   # upgrade
```

---

## 2. `docker run`

```bash
mkdir -p auth data

docker run -d --name aistudio-to-api \
  -p 7860:7860 \
  --shm-size=1g \
  -v "$PWD/auth:/app/configs/auth" \
  -v "$PWD/data:/app/data" \
  -e API_KEYS=your-long-random-key \
  -e WEB_CONSOLE_USERNAME=admin \
  -e WEB_CONSOLE_PASSWORD=your-console-password \
  -e SECURE_COOKIES=false \
  -e TZ=UTC \
  ghcr.io/ibuhub/aistudio-to-api:v1.3.5
```

Three flags are load-bearing:

- **`--shm-size=1g`** — Firefox dies on Docker's 64 MB default `/dev/shm`.
- **`-v .../configs/auth`** — without it you redo the Google login after every restart.
- **`SECURE_COOKIES=false`** — you are on plain HTTP; with `true` the console login silently fails.

```bash
docker logs -f aistudio-to-api
docker stop aistudio-to-api && docker rm aistudio-to-api
```

---

## 3. From source

Use this when you want to modify the application, or to generate `auth-N.json` on a residential IP and upload it to a deployment that Google keeps challenging.

### Prerequisites

| | |
|---|---|
| Node.js | 20+ (24 matches the image) |
| npm | 10+ |
| `unzip` | required by the Camoufox downloader — preinstalled on macOS, `apt install unzip` on Debian/Ubuntu |
| Disk | ~2 GB (node_modules 248 MB + unpacked browser ~1.3 GB) |

On a headless Linux box you also need the Firefox runtime libraries — see [DEPENDENCIES.md § 2](DEPENDENCIES.md#2-system-packages) for the exact `apt-get` line. On macOS and Windows there is nothing extra to install.

### Install

```bash
git clone https://github.com/iBUHub/AIStudioToAPI.git
cd AIStudioToAPI

npm install --no-audit --no-fund --ignore-scripts
```

Takes about 40 seconds and installs 607 packages (~248 MB).

**Do not use `npm ci`** — upstream ships no `package-lock.json`, so it fails immediately. `npm install` is what upstream's own Dockerfile uses. `--ignore-scripts` skips the Husky `prepare` hook, which errors outside a configured git checkout.

Keep the devDependencies: Vite is required to build the console, and `npm start` builds it through a `prestart` hook.

### Get the browser and sign in

```bash
npm run setup-auth
```

One command, two jobs:

1. Downloads Camoufox `135.0.1-beta.24` (**~707 MB** — this is the slow step) into `camoufox-linux/`, `camoufox/` (Windows) or `camoufox-macos/`, and marks it executable.
2. Opens it so you can sign in to Google and open **AI Studio → Build**, then writes `configs/auth/auth-0.json`.

> **`--non-interactive` refuses to run without Google credentials.** It validates
> `--email`/`--password` (or a `users.csv` entry) *before* downloading anything,
> so you cannot use it as a headless "just fetch the browser" step. If you
> already have an `auth-N.json` from elsewhere, skip `setup-auth` entirely and
> use the manual download below — that is the only way to get the browser
> without handing the script a Google password.

If the download is slow or blocked, or you already have a session file, fetch the browser yourself:

```bash
# Linux x86_64
curl -L -o camoufox.zip \
  https://github.com/daijro/camoufox/releases/download/v135.0.1-beta.24/camoufox-135.0.1-beta.24-lin.x86_64.zip
mkdir -p camoufox-linux && unzip -q camoufox.zip -d camoufox-linux
chmod +x camoufox-linux/camoufox
export CAMOUFOX_EXECUTABLE_PATH="$PWD/camoufox-linux/camoufox"

npm run setup-auth      # now skips the download
```

Unpacked it is **~1.3 GB**. If you already have `configs/auth/auth-0.json`, you do not need `setup-auth` at all — drop the file in and go straight to [Configure and run](#configure-and-run).

Swap `lin.x86_64` for `lin.arm64` on aarch64. Other platform archives are on the [release page](https://github.com/daijro/camoufox/releases/tag/v135.0.1-beta.24). Alternatives: `CAMOUFOX_VERSION=<version>` to pin a different build, `CAMOUFOX_URL=<direct zip url>` to skip release resolution entirely.

To add more accounts, run `npm run setup-auth` again — it writes the next free `auth-N.json`. For many accounts at once, `npm run setup-auth-batch` reads a CSV; see the `SETUP_AUTH_BATCH_*` variables in [ENVIRONMENT.md](ENVIRONMENT.md#setup-script-variables-cli-only).

### Configure and run

```bash
cp .env.example .env
$EDITOR .env            # API_KEYS, WEB_CONSOLE_PASSWORD, SECURE_COOKIES=false

npm start               # builds the console, then serves on :7860
```

Other entry points:

```bash
npm run quick-start     # skip the UI rebuild (no prestart hook) — faster restarts
npm run dev             # server with hot reload + UI watch build
npm run dev:server      # server only
npm run dev:ui          # UI watch build only
npm run build:ui        # build the console once
```

Code quality, if you are contributing upstream:

```bash
npm run lint            # eslint + stylelint
npm run lint:fix
npm run format          # prettier
npm run format:check
```

---

## Moving a local session to Diploi

The reason to bother with the source install: Google is far more willing to complete a sign-in from a residential IP than from a datacenter.

1. Run `npm run setup-auth` locally and finish the Google login.
2. `configs/auth/auth-0.json` now exists.
3. Open your Diploi deployment's console → account page → upload that file (or a zip of several).
4. Restart the component. It picks the session up from the persistent volume.

Handle the file like a password. It is a live Google session — whoever holds it is signed in as that account.

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Missing "unzip" command` | `apt install unzip` (Debian/Ubuntu) or `brew install unzip` |
| Camoufox download times out | download manually and set `CAMOUFOX_EXECUTABLE_PATH` (above) |
| Browser exits instantly on Linux | missing Firefox runtime libs — [DEPENDENCIES.md § 2](DEPENDENCIES.md#2-system-packages) |
| Browser exits instantly in Docker | add `--shm-size=1g` |
| Console login loops back to the login page | set `SECURE_COOKIES=false` when serving over HTTP |
| `no valid authentication sources` | no `configs/auth/auth-N.json` yet — run `npm run setup-auth` |
| Port 7860 already in use | `PORT=8080` in `.env`, and remap `-p 8080:7860` for Docker |
| Streaming responses truncate | `STREAMING_MODE=fake` |

---

## Links

- Upstream README — <https://github.com/iBUHub/AIStudioToAPI/blob/main/README_EN.md>
- Upstream API examples — <https://github.com/iBUHub/AIStudioToAPI/blob/main/docs/en/api-examples.md>
- Auto-fill / batch login guide — <https://github.com/iBUHub/AIStudioToAPI/blob/main/docs/en/auto-fill-guide.md>
- Camoufox releases — <https://github.com/daijro/camoufox/releases>
