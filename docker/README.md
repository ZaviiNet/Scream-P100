# Scream P100 in Docker on Unraid

This image runs **Qwen4-35B-A3B on `q4e`**, the recommended engine for two Tesla P100 16 GB cards.

## Requirements on the Unraid host

- Unraid with the **NVIDIA driver** installed and **Pascal (Tesla P100) support**. The 580 driver branch is the
  last one that supports Pascal; if Unraid offers a newer driver that drops Pascal, choose 580 or older.
- **Both Tesla P100 16 GB** cards visible to Unraid, **Above 4G Decoding** enabled in BIOS, and ideally each card in
  a PCIe Gen3 x16 slot.
- **64 GB+ system RAM** (the engine maps about 40 GiB once loaded).
- **About 40 GB free** in the `/data` mapping for the model and setup files. Use an appdata share backed by an SSD
  cache pool, not the parity array.
- Optional: on Intel boards with VT-d, add `iommu=pt` to the Unraid kernel command line (otherwise P2P copies can
  run much slower or land as zeros and the engine falls back to host memory).

## Prebuilt image

A prebuilt image is published to GitHub Container Registry:

```bash
docker pull ghcr.io/zaviinet/scream-p100:latest
```

If the package is private, log in first with a GitHub token that has `read:packages`:

```bash
echo "$GHCR_TOKEN" | docker login ghcr.io -u ZaviiNet --password-stdin
```

## Or build the image on the Unraid terminal

```bash
cd /mnt/user/appdata
git clone --depth 1 https://github.com/Megla123/Scream-P100.git
cd Scream-P100
docker build -t scream-p100:latest .
```

The build compiles the `q4e` engine with CUDA 12.4 (`sm_60`) and takes roughly 6-10 minutes.

> If you add the Dockerfile from this repo to your own checkout, make sure `Dockerfile`, `.dockerignore`,
> `docker/entrypoint.sh`, `docker/docker-compose.yml`, and `unraid/scream-p100.xml` are present.

## Run it (pick one)

### 1. Docker Compose (Compose Manager plugin)

Use the root `docker-compose.yml` (pulls `ghcr.io/zaviinet/scream-p100:latest`):

```bash
cd /mnt/user/appdata/Scream-P100
docker compose up -d
```

Check progress:

```bash
docker logs -f scream-p100
```

### 2. Unraid Docker UI template

Copy `unraid/scream-p100.xml` to:

```
/boot/config/plugins/dockerMan/templates-user/my-scream-p100.xml
```

Then create the container from **Docker -> Add Container -> Scream-P100** (select the existing
`scream-p100:latest` image). If the template is not visible, use **Add Container** manually with:

- Repository: `scream-p100:latest` (built locally; do not pull)
- Network: `bridge`
- Port: `8080` -> `8080`
- Path: `/mnt/user/appdata/scream-p100` -> `/data`
- Extra Parameters: `--runtime=nvidia --shm-size=2g`
- Environment:
  - `NVIDIA_VISIBLE_DEVICES=all`
  - `NVIDIA_DRIVER_CAPABILITIES=compute,utility`
  - `SCREAM_PROFILE=profile.json` (or `profile-one.json` for one chat at a time)

### 3. Plain `docker run`

```bash
docker run -d --name scream-p100 --restart unless-stopped \
  --runtime=nvidia --shm-size=2g \
  -e NVIDIA_VISIBLE_DEVICES=all \
  -e NVIDIA_DRIVER_CAPABILITIES=compute,utility \
  -e SCREAM_PROFILE=profile.json \
  -p 8099:8080 \
  -v /mnt/user/appdata/scream-p100:/data \
  scream-p100:latest
```

## First start

The entrypoint runs `setup.sh` on first start (and re-checks it on later starts). It:

1. clones Strata v0.2.9 into `/data/strata-v0.2.9` and creates its Python venv;
2. downloads Qwen4-35B-A3B UD-Q4_K_XL (~36 GB) and the picture projector (~0.9 GB) into `/data/models`;
3. builds the picture encoder;
4. writes `/data/profile.json` (four chats at once) and `/data/profile-one.json` (one chat at a time).

Then the server loads the model into RAM/VRAM (about 5 minutes) and listens on port 8080. Watch with:

```bash
docker logs -f scream-p100
```

## API

OpenAI-compatible endpoint:

```bash
curl http://UNRAID_IP:8099/v1/models
curl http://UNRAID_IP:8099/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"qwen4-35b-a3b-ud-q4_k_xl","messages":[{"role":"user","content":"Hello"}],"max_tokens":128}'
```

Use `http://UNRAID_IP:8099/v1` as the base URL in Open WebUI, SillyTavern, Cline, etc.

## Configuration switches

| Variable | Default | Meaning |
|---|---|---|
| `SCREAM_PROFILE` | `profile.json` | `profile.json` = four chats at once; `profile-one.json` = one chat at a time (faster long reads) |
| `SCREAM_QUANT` | `q4_k_xl` | `q4_k_xl`, `q5_k_xl`, `q3_k_xl`, or `abliterated` (a new quant needs a matching setup run; remove `/data/profile*.json` when changing to let setup rewrite them) |
| `SCREAM_GPU` | auto | Two card indices as `nvidia-smi` shows them inside the container, e.g. `0,1` |
| `SCREAM_NO_PICTURES` | `0` | `1` skips the projector download and vision encoder build |
| `SCREAM_SKIP_SETUP` | `0` | `1` skips the setup check and starts `run.sh` directly |
| `HF_TOKEN` | empty | Hugging Face token for downloads |
| `SCREAM_RUN_ARGS` | empty | Extra arguments appended to `run.sh` (for example `--strata /data/strata-v0.2.9`) |

## Notes / troubleshooting

- **`NVIDIA_VISIBLE_DEVICES=all` vs one card:** this project requires **exactly two** P100 16 GB cards (sm_60).
  If Unraid has other GPUs, set `NVIDIA_VISIBLE_DEVICES` to the two P100 indices or UUIDs, or set `SCREAM_GPU`.
- **P100 shows as unsupported / CUDA error:** check the Unraid NVIDIA driver branch supports Pascal (580 or older),
  and that both cards are passed through (`nvidia-smi` inside the container should list two `Tesla P100-PCIE-16GB`).
- **`nvidia-smi` missing in container:** set `NVIDIA_DRIVER_CAPABILITIES=compute,utility`.
- **Slow or wrong P2P results:** confirm Above 4G Decoding is enabled and `iommu=pt` is set on Intel VT-d hosts. The
  engine has a P2P self-check at startup and falls back to host memory if peer access is unusable (slower).
- **Container killed / OOM:** the engine needs ~40 GiB of host RAM when loaded; don't run other memory-heavy
  containers on the same server.
- **Updating:** rebuild the image (`git pull && docker build -t scream-p100:latest .`), stop the old container,
  recreate it with the same `/data` volume. `setup.sh` keeps existing `profile*.json`.
- **Never build the image while a loaded engine is running** if the server is low on RAM.
