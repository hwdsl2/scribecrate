[English](README.md) | [简体中文](docs/README-zh.md) | [繁體中文](docs/README-zh-Hant.md) | [Русский](docs/README-ru.md)

# ScribeCrate

**Open-source, self-hosted transcription API.**

[![Build Status](https://github.com/hwdsl2/scribecrate/actions/workflows/main.yml/badge.svg)](https://github.com/hwdsl2/scribecrate/actions/workflows/main.yml) &nbsp;[![Docker Pulls](https://raw.githubusercontent.com/hwdsl2/badges/main/img/docker-pulls-whisper-server.svg)](https://hub.docker.com/r/hwdsl2/whisper-server) &nbsp;[![License: MIT](docs/images/license.svg)](https://opensource.org/licenses/MIT) &nbsp;[![Open In Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://selfhostedaistack.com/scribecrate-notebook)

ScribeCrate is a self-hosted speech-to-text API for transcribing audio, generating subtitles, and translating speech into English. It provides OpenAI-compatible transcription and translation endpoints using [Whisper](https://github.com/openai/whisper) models, powered by [faster-whisper](https://github.com/SYSTRAN/faster-whisper). Deploy with Docker on CPU or an NVIDIA GPU.

> Previously known as `docker-whisper`, maintained by [hwdsl2](https://github.com/hwdsl2). The Docker image name remains `hwdsl2/whisper-server`.

**Features:**

- **OpenAI-compatible API:** `POST /v1/audio/transcriptions` and `POST /v1/audio/translations` endpoints for integration with clients that support the OpenAI Whisper API.
- **Private, local processing:** audio stays on your server and is not sent to third parties for transcription.
- **Speaker diarization:** identify who is speaking in each segment with the optional local [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) extension.
- **Streaming results:** add `stream=true` to receive transcription segments via Server-Sent Events as they are decoded, without waiting for the entire uploaded file to finish processing.
- **Whisper model support:** choose from `tiny`, `base`, `small`, `medium`, `large-v3`, `large-v3-turbo`, and more.
- **CPU and GPU support:** run on CPU or accelerate inference with an NVIDIA GPU using the `:cuda` image.
- **Broad audio format support:** MP3, M4A, WAV, WebM, OGG, FLAC, and other audio formats supported by FFmpeg.
- **Flexible output:** JSON, plain text, verbose JSON, SRT subtitles, and WebVTT subtitles.
- **Offline operation:** run without internet access using pre-cached models and `WHISPER_LOCAL_ONLY`.
- **Automated builds:** images are automatically built and published through [GitHub Actions](https://github.com/hwdsl2/scribecrate/actions), with publicly accessible build workflows.

**Try it online:** [Open in Colab](https://selfhostedaistack.com/scribecrate-notebook) (no Docker or local installation required)

Also available as part of the [Self-Hosted AI Stack](https://github.com/hwdsl2/self-hosted-ai-stack), which deploys a complete self-hosted AI stack with a single command.

> 📘 **The Self-Hosted AI Builder’s Guide** shows how to configure this service and connect it to other self-hosted AI tools. **Ebook now $0.99** on [Kindle](https://books2read.com/aiguide?store=amazon) and [Google Play](https://books2read.com/aiguide?store=google) · [Paperback](https://books2read.com/aiguide?store=amazon-paperback&format=PAPERBACK)

## Quick start

Use this command to start ScribeCrate:

```bash
docker run \
    --name whisper \
    --restart=always \
    -v whisper-data:/var/lib/whisper \
    -p 9000:9000 \
    -d hwdsl2/whisper-server
```

<details>
<summary><strong>GPU quick start (NVIDIA CUDA)</strong></summary>

If you have an NVIDIA GPU, use the `:cuda` image for hardware-accelerated inference:

```bash
docker run \
    --name whisper \
    --restart=always \
    --gpus=all \
    -v whisper-data:/var/lib/whisper \
    -p 9000:9000 \
    -d hwdsl2/whisper-server:cuda
```

**Requirements:** NVIDIA GPU, [NVIDIA driver](https://www.nvidia.com/en-us/drivers/) 575.57.08+ (Linux) or 576.57+ (Windows), and the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) installed on the host. The `:cuda` image is `linux/amd64` only.

</details>

<details>
<summary><strong>Build for AMD GPU (ROCm)</strong></summary>

The ROCm image is built for one GPU ISA. Find yours with `rocminfo` (for
example, `gfx1150`), then build the smallest image and run it on Linux:

```bash
docker build --build-arg ROCM_ARCH=gfx1150 -f Dockerfile.rocm -t whisper-rocm .
docker run \
    --name whisper \
    --restart=always \
    --device=/dev/kfd \
    --device=/dev/dri \
    --security-opt=seccomp=unconfined \
    -e WHISPER_DEVICE=cuda \
    -e WHISPER_COMPUTE_TYPE=float16 \
    -v whisper-data:/var/lib/whisper \
    -p 9000:9000 \
    -d whisper-rocm
```

This default source build compiles rocRAND, rocSOLVER, and CTranslate2 for
`ROCM_ARCH` and produces the smallest runtime. To trade image size for a faster
build using upstream prebuilt libraries, add `--build-arg ROCM_BUILD=prebuilt`.
The resulting image only runs on GPUs matching `ROCM_ARCH`.

</details>

**Important:** This image requires at least 700 MB of available RAM for the default `base` model. Systems with 512 MB or less of RAM are not supported.

> [!NOTE]
> For internet-facing deployments, use a [reverse proxy](#using-a-reverse-proxy) to add HTTPS. Also replace `-p 9000:9000` with `-p 127.0.0.1:9000:9000` in the `docker run` command above, to prevent direct access to the unencrypted port.

The Whisper `base` model (~145 MB) is downloaded and cached on first start. Check the logs to confirm the server is ready:

```bash
docker logs whisper
```

Once you see "ScribeCrate transcription server is ready", retrieve the API key generated for a fresh install with the persistent volume shown above:

```bash
scribe_api_key="$(docker exec whisper whisper_manage --getkey)"
```

Transcribe your first audio file, replacing `your_server_ip` with your server address and `audio.mp3` with your audio file:

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@audio.mp3 \
    -F model=whisper-1
```

**Response:**
```json
{"text": "Your transcribed text appears here."}
```

**Tip:** Need a sample audio file to test? Download this English speech sample (WAV, MIT License) from the [Azure Samples](https://github.com/Azure-Samples/cognitive-services-speech-sdk) repository:

```bash
curl -L -o sample_speech.wav \
    "https://github.com/Azure-Samples/cognitive-services-speech-sdk/raw/master/sampledata/audiofiles/katiesteve.wav"

curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@sample_speech.wav \
    -F model=whisper-1
```

Alternatively, you may [set up Whisper without Docker](https://github.com/hwdsl2/whisper-install). To learn more about how to use this image, read the sections below.

## ScribeCrate vs. ScribeCrate Live

ScribeCrate Live is a separately deployed server powered by [WhisperLive](https://github.com/collabora/WhisperLive).

| | **ScribeCrate** | [ScribeCrate Live](https://github.com/hwdsl2/scribecrate-live) |
|---|---|---|
| **Use case** | Transcribe complete audio files | Live microphone / real-time audio streaming |
| **Protocol** | HTTP REST | WebSocket (streaming) + HTTP REST |
| **Latency** | JSON after processing; segments via SSE | Progressive segment updates |
| **Best for** | Meeting recordings, uploaded audio | Browser capture, RTSP streams, live captions |
| **Image size** | ~190 MB (~3.1 GB for `:cuda`) | ~580 MB (~4.3 GB for `:cuda`) |

## Community

- 📬 [Get project updates and free deployment guides](https://selfhostedstack.beehiiv.com/subscribe?utm_campaign=ai) (1–2 emails/month)
- 💬 Join the [r/selfhostedstack](https://www.reddit.com/r/selfhostedstack/) community for discussions and showcases
- ⭐ Star the repository if you find it useful — it helps others discover it

<details>
<summary>Self-hosted VPN & networking projects</summary>

- [Setup IPsec VPN](https://github.com/hwdsl2/setup-ipsec-vpn)
- [IPsec VPN on Docker](https://github.com/hwdsl2/docker-ipsec-vpn-server)
- [WireGuard](https://github.com/hwdsl2/docker-wireguard)
- [OpenVPN](https://github.com/hwdsl2/docker-openvpn)
- [Headscale](https://github.com/hwdsl2/docker-headscale)

</details>

## Requirements

- A Linux server (local or cloud) with Docker installed
- Supported architectures: `amd64` (x86_64), `arm64` (e.g. Raspberry Pi 4/5, AWS Graviton)
- Minimum RAM: ~700 MB free for the default `base` model (see [model table](#switching-models))
- Internet access for the initial model download (the model is cached locally afterwards). Not required if using `WHISPER_LOCAL_ONLY=true` with pre-cached models.

**For GPU acceleration (`:cuda` image):**

- NVIDIA GPU with CUDA support (Compute Capability 6.0+)
- [NVIDIA driver](https://www.nvidia.com/en-us/drivers/) 575.57.08+ (Linux) or 576.57+ (Windows) installed on the host
- [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) installed
- The `:cuda` image supports `linux/amd64` only

**For AMD GPU acceleration (locally built ROCm image):**

- Linux `amd64` host with an AMD GPU supported by
  [ROCm 7.2.1](https://rocm.docs.amd.com/projects/install-on-linux/en/docs-7.2.1/reference/system-requirements.html)
  and a compatible AMD kernel-mode driver installed on the host
- Docker Engine with access to the `/dev/kfd` and `/dev/dri` device nodes
- The image must be built with `ROCM_ARCH` set to the GPU ISA reported by
  `rocminfo` (for example, `gfx1150`); the resulting image only supports that ISA
- `--device=/dev/kfd`, `--device=/dev/dri`, and
  `--security-opt=seccomp=unconfined` when starting the container

For internet-facing deployments, see [Using a reverse proxy](#using-a-reverse-proxy) to add HTTPS.

## Download

Get the trusted build from the [Docker Hub registry](https://hub.docker.com/r/hwdsl2/whisper-server/):

```bash
docker pull hwdsl2/whisper-server
```

For NVIDIA GPU acceleration, pull the `:cuda` tag instead:

```bash
docker pull hwdsl2/whisper-server:cuda
```

Alternatively, you may download from [Quay.io](https://quay.io/repository/hwdsl2/whisper-server):

```bash
docker pull quay.io/hwdsl2/whisper-server
docker image tag quay.io/hwdsl2/whisper-server hwdsl2/whisper-server
```

CPU images support `linux/amd64` and `linux/arm64`. The `:cuda` tag supports `linux/amd64` only.

## Environment variables

All variables are optional. Fresh installs with a mounted `/var/lib/whisper` volume auto-generate a Bearer token. Existing installs without a key remain open for backward compatibility.

This Docker image uses the following variables, that can be declared in an `env` file (see [example](whisper.env.example)):

| Variable | Description | Default |
|---|---|---|
| `WHISPER_MODEL` | Whisper model to use. See [model table](#switching-models) for options. | `base` |
| `WHISPER_LANGUAGE` | Default transcription language. BCP-47 code (e.g. `en`, `fr`, `de`, `zh`, `ja`) or `auto` to autodetect. | `auto` |
| `WHISPER_PORT` | HTTP port for the API (1–65535). | `9000` |
| `WHISPER_DEVICE` | Compute device: `cpu`, `cuda`, or `auto`. Use `cuda` with the `:cuda` image for GPU acceleration. `auto` detects GPU and falls back to CPU. | `cpu` |
| `WHISPER_COMPUTE_TYPE` | Quantization / compute type. `int8` is recommended for CPU; `float16` is recommended for CUDA. | `int8` (CPU) / `float16` (CUDA) |
| `WHISPER_THREADS` | CPU threads for inference. Set to the number of physical cores for best latency. | `2` |
| `WHISPER_API_KEY` | Optional Bearer token. Fresh persistent installs auto-generate one. If set, all API requests must include `Authorization: Bearer <key>`. Set explicitly empty to disable authentication. | Auto-generated for fresh persistent installs |
| `WHISPER_LOG_LEVEL` | Log level: `DEBUG`, `INFO`, `WARNING`, `ERROR`, `CRITICAL`. | `INFO` |
| `WHISPER_BEAM` | Beam size for transcription and translation decoding. Higher values may improve accuracy at the cost of speed. Use `1` for fastest (greedy) decoding. | `5` |
| `WHISPER_MAX_REQUEST_BEAM` | Maximum beam size allowed for the per-request `beam` override. Set to `0` to disable this limit. | `10` |
| `WHISPER_CONDITION_ON_PREVIOUS_TEXT` | Condition decoding windows on previous text. Setting `false` may reduce repetition feedback loops but can reduce consistency between windows. | `true` |
| `WHISPER_NO_REPEAT_NGRAM_SIZE` | Restrict repeated token n-grams within decoding. `0` disables this restriction; canonical decimal integer `0` through `2147483647`. N-grams are sequences of model tokens, not necessarily whole words. | `0` |
| `WHISPER_MAX_UPLOAD_MB` | Maximum uploaded audio file size in MB. Requests above this limit return HTTP 413. Set to `0` to disable the limit. | `1024` |
| `WHISPER_LOCAL_ONLY` | When set to any non-empty value (e.g. `true`), disables automatic HuggingFace and diarization ONNX model downloads. For offline or air-gapped deployments with pre-cached models. | *(not set)* |
| `WHISPER_WORD_TIMESTAMPS` | When set to `true`, enables word-level timestamps globally for all requests. The `verbose_json` output will include a top-level `words` array with per-word timing and confidence. Can also be enabled per-request via `timestamp_granularities[]=word`. | *(not set)* |
| `WHISPER_DIARIZATION` | Set to `true` to enable speaker diarization. Identifies who is speaking in each segment. Uses [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) with pyannote segmentation-3.0 ONNX models (~46 MB with the default embedding model, auto-downloaded on first use). Not supported in streaming mode. | *(not set)* |
| `WHISPER_DIARIZE_EMBEDDING_MODEL` | Speaker embedding model filename from the sherpa-onnx [speaker-recongition-models](https://github.com/k2-fsa/sherpa-onnx/releases/tag/speaker-recongition-models) release. The default is Mandarin-trained; for English, consider `wespeaker_en_voxceleb_resnet34_LM.onnx` or `nemo_en_titanet_large.onnx`. See [speaker embedding model](#speaker-diarization). | `3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx` |
| `WHISPER_DIARIZE_NUM_SPEAKERS` | Exact number of speakers (if known). Improves clustering accuracy. Set to `-1` or leave unset for auto-detection. | `-1` |
| `WHISPER_DIARIZE_THREADS` | CPU threads per segmentation/embedding model. Canonical decimal integer `1` through `2147483647`; unset/empty inherits `WHISPER_THREADS`. | `WHISPER_THREADS` |
| `WHISPER_DIARIZE_THRESHOLD` | Clustering threshold for auto-detection. Lower = more speakers detected, higher = fewer. Ignored when exact speaker count is set. | `0.5` |
| `WHISPER_DISABLE_USAGE_COUNTS` | Set to `1` to disable anonymous aggregate usage counts. | *(not set)* |

**Note:** In your `env` file, you may enclose values in single quotes, e.g. `VAR='value'`. Do not add spaces around `=`. If you change `WHISPER_PORT`, update the `-p` flag in the `docker run` command accordingly.

The repetition controls apply to transcription and translation, both batch and SSE. For repetition-prone recordings, optionally try `WHISPER_CONDITION_ON_PREVIOUS_TEXT=false` and `WHISPER_NO_REPEAT_NGRAM_SIZE=3`. This may suppress legitimate repeated speech or reduce consistency between decoding windows; it does not guarantee hallucination-free output.

These settings accept surrounding ASCII whitespace and at most one matching pair of outer quotes. Empty values use defaults. Booleans accept ASCII case-insensitive `true`/`false`; integers must use ASCII digits, without signs or leading zeros. Invalid nonempty values stop startup before model loading.

A bind-mounted `api_server.py` overrides the API bundled with the image. Remove the mount to use the bundled API, or update your custom copy when upgrading. When replacing scripts manually, use `api_server.py`, `diarizer.py`, and `diarization_models.py` from the same revision.

After editing a bind-mounted `/whisper.env`, restart the container. If it still sees the old file contents, recreate only that container. Changes to Docker/Compose container environment variables or the image require recreation, preserving the existing volumes and Compose project. A restart alone does not apply these changes.

Removing these options restores the decoding defaults. Do not delete model volumes when updating or rolling back.

Example using an `env` file:

```bash
cp whisper.env.example whisper.env
# Edit whisper.env with your settings, then:
docker run \
    --name whisper \
    --restart=always \
    -v whisper-data:/var/lib/whisper \
    -v ./whisper.env:/whisper.env:ro \
    -p 9000:9000 \
    -d hwdsl2/whisper-server
```

The bind-mounted env file is read on startup. Restart the container to apply edits; if it still sees the old file contents, recreate it using the same volumes.

<details>
<summary>Alternatively, pass it with <code>--env-file</code></summary>

```bash
docker run \
    --name whisper \
    --restart=always \
    -v whisper-data:/var/lib/whisper \
    -p 9000:9000 \
    --env-file=whisper.env \
    -d hwdsl2/whisper-server
```

</details>

## Secret files

`WHISPER_API_KEY_FILE` optionally loads the API key from a mounted file. Existing configuration works as before when file inputs are unset.

Use a compatible image and a readable, nonempty file. Leave each matching direct variable unset, including empty assignments in container settings or the mounted env file. See the [Compose example](docs/examples/compose.secrets.yml) and expand the instructions below before changing credential sources.

File-sourced auth keys are not saved in the data volume. Before disabling file mode or downgrading, configure another supported credential source to avoid legacy unauthenticated operation.

<details>
<summary>Setup, rotation and rollback</summary>

**Setup**

The mounted env file keeps its existing precedence. Conflicting sources, an empty file path or an invalid file stop startup before credential/configuration writes.

**Note:** If the matching direct variable is inherited from `-e` or Compose `environment`, remove its assignment and recreate the container. Alternatively, remove any direct assignment from the bind-mounted `whisper.env`, add the matching `unset` command (for example, `unset WHISPER_API_KEY`) before the `_FILE` assignment, and restart once the updated file is visible. This command works in the shell-sourced bind-mounted file; Docker `--env-file` and Compose `env_file` do not execute shell commands. The workaround leaves the old credential in the container configuration until recreation.

Use a readable, nonempty regular file (a symlink to one is accepted). Paths may contain spaces. Only terminal LF/CRLF sequences are removed; embedded line breaks, lone CR, NUL and other controls are rejected. Bearer tokens may contain ASCII letters, digits and `-._~+/`, with optional trailing `=` padding. External permissions and ownership are unchanged.

Choose a compatible published image, or optionally build a local CPU image from this checkout. For a local build, merge the existing configuration with the [Compose override](docs/examples/compose.secrets.yml):

```bash
docker build -t scribecrate:secret-files-candidate .
SECRET_FILE_IMAGE=scribecrate:secret-files-candidate SECRET_FILE_PATH=/absolute/path/to/api-key \
  docker compose -f docker-compose.yml -f docs/examples/compose.secrets.yml config
```

Review the merged configuration before starting only the affected service with the same project, volumes and file arguments. Remove its direct-key assignment first. CUDA deployments must use a compatible CUDA build and their existing CUDA Compose file. Older published images may ignore these inputs; select an image containing this implementation.

**Credential storage**

File-sourced auth keys are not written to persistent `.api_key` files. Existing saved keys remain available when file mode is removed. Management helpers use a private 0700 directory and atomic 0600 startup snapshot under `/run/whisper-secrets`; `/run` is not necessarily memory-backed. Snapshots are replaced on startup or removed when file mode ends, so source edits/deletion do not change the key reported by `--getkey`. Runtime state is not included in data-volume backups.

File mode requires writable private runtime storage. If you replace `/run` or use a read-only root filesystem, provision the snapshot directory with the service UID and mode 0700.

Upstream processes may still receive the values in environments or arguments; `_FILE` does not provide encryption.

Back up the external secret source separately from container data.

**Rotation and rollback**

Rotation is startup-based. After making new contents visible, restart the affected container and refresh credential consumers. Changing the container's environment configuration or mounts requires recreation. Atomic replacement of a bind-mounted host file can leave the old inode mounted; verify visibility and recreate the affected container if needed. Keep persistent volumes and backups. Before downgrading, configure a direct/saved credential supported by the older image and verify protected requests with correct, wrong and missing credentials.

**Compatibility**

CI covers image builds, authentication and standalone Docker Compose secret mounts for the tested variants. Podman, rootless operation, Podman Compose, Swarm, Kubernetes and GPU acceleration were not tested.

</details>

## Using docker-compose

```bash
cp whisper.env.example whisper.env
# Edit whisper.env as needed, then:
docker compose up -d
docker logs whisper
```

Example `docker-compose.yml` (already included):

```yaml
services:
  whisper:
    image: hwdsl2/whisper-server
    container_name: whisper
    restart: always
    ports:
      - "9000:9000/tcp"  # For a host-based reverse proxy, change to "127.0.0.1:9000:9000/tcp"
    volumes:
      - whisper-data:/var/lib/whisper
      - ./whisper.env:/whisper.env:ro

volumes:
  whisper-data:
    name: whisper-data
```

> [!NOTE]
> For internet-facing deployments, use a [reverse proxy](#using-a-reverse-proxy) to add HTTPS. Also change `"9000:9000/tcp"` to `"127.0.0.1:9000:9000/tcp"` in `docker-compose.yml`, to prevent direct access to the unencrypted port.

<details>
<summary><strong>Using docker-compose with GPU (NVIDIA CUDA)</strong></summary>

A separate `docker-compose.cuda.yml` is provided for GPU deployments:

```bash
cp whisper.env.example whisper.env
# Edit whisper.env as needed, then:
docker compose -f docker-compose.cuda.yml up -d
docker logs whisper
```

Example `docker-compose.cuda.yml` (already included):

```yaml
services:
  whisper:
    image: hwdsl2/whisper-server:cuda
    container_name: whisper
    restart: always
    ports:
      - "9000:9000/tcp"  # For a host-based reverse proxy, change to "127.0.0.1:9000:9000/tcp"
    volumes:
      - whisper-data:/var/lib/whisper
      - ./whisper.env:/whisper.env:ro
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]

volumes:
  whisper-data:
    name: whisper-data
```

</details>

## API reference

ScribeCrate provides endpoints compatible with OpenAI's [audio transcription](https://developers.openai.com/api/reference/resources/audio/subresources/transcriptions/methods/create) and [audio translation](https://developers.openai.com/api/reference/resources/audio/subresources/translations/methods/create) interfaces. For clients using the OpenAI SDK, configure the base URL and use your ScribeCrate API key:

**Authentication:** Fresh persistent installs require an API key. Retrieve it for the SDK configuration and `curl` examples below:

```bash
scribe_api_key="$(docker exec whisper whisper_manage --getkey)"

export OPENAI_BASE_URL="http://your_server_ip:9000/v1"
export OPENAI_API_KEY="$scribe_api_key"
```

If API key authentication is disabled, omit the `Authorization` header in curl examples. OpenAI SDK clients still require a nonempty key; set `OPENAI_API_KEY=unused`.

Speaker diarization, when enabled, is a local sherpa-onnx extension and is not equivalent to OpenAI diarization models. OpenAI-only transcription options such as `gpt-4o-transcribe-diarize`, `response_format=diarized_json`, `include=logprobs`, `chunking_strategy`, `known_speaker_names`, and `known_speaker_references` are not supported and return `400`.

### Transcribe audio

```
POST /v1/audio/transcriptions
Content-Type: multipart/form-data
```

**Parameters:**

| Parameter | Type | Required | Description |
|---|---|---|---|
| `file` | file | ✅ | Audio file. Supported formats: `mp3`, `mp4`, `m4a`, `wav`, `webm`, `ogg`, `flac` and all other formats supported by ffmpeg. |
| `model` | string | ✅ | Pass `whisper-1` (value is accepted but the active model is always used). |
| `language` | string | — | BCP-47 language code. Overrides `WHISPER_LANGUAGE` for this request. |
| `prompt` | string | — | Optional text to guide the model's style or continue a previous segment. |
| `response_format` | string | — | Output format. Default: `json`. See [response formats](#response-formats). Ignored when `stream=true`. OpenAI-only `diarized_json` is not supported. |
| `temperature` | float | — | Sampling temperature (0–1). Default: `0`. |
| `stream` | boolean | — | Enable SSE streaming. When `true`, segments are returned as `text/event-stream` events as they are decoded. Default: `false`. |
| `timestamp_granularities[]` | array | — | Timestamp granularities to populate. Values: `word`, `segment`. When `word` is included, `verbose_json` output includes a top-level `words` array. Default: `["segment"]`. |

**Local faster-whisper extension:** You can set `beam` to override `WHISPER_BEAM` for a single transcription or translation request. This is not part of the OpenAI API schema, so do not send it to the hosted OpenAI API or strict OpenAI-compatible gateways. The default per-request cap is `10` (`WHISPER_MAX_REQUEST_BEAM`); set that variable to `0` to disable the cap. Beam search mainly affects deterministic decoding when `temperature=0`.

**Example:**

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@meeting.m4a \
    -F model=whisper-1 \
    -F language=en
```

With API key authentication:

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer your_api_key" \
    -F file=@audio.mp3 \
    -F model=whisper-1
```

### Response formats

| `response_format` | Description |
|---|---|
| `json` | `{"text": "..."}` — default, matches OpenAI's basic response |
| `text` | Plain text, no JSON wrapper |
| `verbose_json` | Full JSON with language, duration, per-segment timestamps, log-probabilities |
| `srt` | SubRip subtitle format (`.srt`) |
| `vtt` | WebVTT subtitle format (`.vtt`) |

**Example — stream segments as they are decoded:**

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@long-audio.mp3 \
    -F model=whisper-1 \
    -F stream=true
```

**SSE response** (uses the [OpenAI streaming transcription protocol](https://developers.openai.com/api/docs/guides/speech-to-text#streaming)):

```
data: {"type":"transcript.text.delta","delta":"Hello, how are you?"}

data: {"type":"transcript.text.delta","delta":" I'm doing well, thank you."}

data: {"type":"transcript.text.done","text":"Hello, how are you? I'm doing well, thank you."}

data: [DONE]
```

The first delta typically arrives within 1–3 seconds of upload. Each `transcript.text.delta` event contains the incremental text for the segment just decoded. The final `transcript.text.done` event contains the full assembled transcript, equivalent to the standard `json` response.

<details>
<summary><strong>Example — stream from a browser using <code>fetch</code></strong></summary>

```javascript
const form = new FormData();
form.append("file", audioBlob, "audio.webm");
form.append("model", "whisper-1");
form.append("stream", "true");

const res = await fetch("http://your_server_ip:9000/v1/audio/transcriptions", {
  method: "POST",
  headers: { Authorization: "Bearer your_api_key" },
  body: form,
});

const reader = res.body.getReader();
const decoder = new TextDecoder();
let buffer = "";

while (true) {
  const { done, value } = await reader.read();
  if (done) break;
  buffer += decoder.decode(value, { stream: true });
  // SSE frames are separated by "\n\n"; split and process complete frames
  const frames = buffer.split("\n\n");
  buffer = frames.pop(); // keep any incomplete trailing frame
  for (const frame of frames) {
    if (!frame.startsWith("data: ")) continue;
    const payload = frame.slice(6);
    if (payload.startsWith("[DONE]")) break;
    const event = JSON.parse(payload);
    if (event.type === "transcript.text.delta") console.log(event.delta);
    if (event.type === "transcript.text.done") console.log("Full text:", event.text);
  }
}
```

</details>

**Example — get SRT subtitles:**

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@video.mp4 \
    -F model=whisper-1 \
    -F response_format=srt
```

**Example — verbose JSON with timestamps:**

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@audio.mp3 \
    -F model=whisper-1 \
    -F response_format=verbose_json
```

**Example — verbose JSON with word-level timestamps:**

```bash
curl http://your_server_ip:9000/v1/audio/transcriptions \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@audio.mp3 \
    -F model=whisper-1 \
    -F response_format=verbose_json \
    -F "timestamp_granularities[]=word"
```

When `timestamp_granularities[]` includes `word`, the `verbose_json` response includes a top-level `words` array:

```json
{
  "word": "hello",
  "start": 0.5,
  "end": 0.8,
  "probability": 0.98
}
```

### Translate audio

```
POST /v1/audio/translations
Content-Type: multipart/form-data
```

Translates audio in any language to English text. Compatible with [OpenAI's audio translation endpoint](https://developers.openai.com/api/reference/resources/audio/subresources/translations/methods/create). Accepts the common translation parameters. The output is always in English.

> **Note:** For speech-to-English translation, use a multilingual non-turbo model such as `base`, `small`, `medium`, or `large-v3`. English-only (`.en`) models do not support this task, and `large-v3-turbo` / `turbo` are not trained for translation. Batch and streaming translation requests return HTTP 400 for these loaded models. The request's `model` field does not override server-side `WHISPER_MODEL`.

**Example:**

```bash
curl http://your_server_ip:9000/v1/audio/translations \
    -H "Authorization: Bearer $scribe_api_key" \
    -F file=@french_audio.mp3 \
    -F model=whisper-1
```

### List models

```
GET /v1/models
```

Returns the active model in OpenAI-compatible format.

```bash
curl http://your_server_ip:9000/v1/models -H "Authorization: Bearer $scribe_api_key"
```

### Interactive API docs

An interactive Swagger UI is available at:

```
http://your_server_ip:9000/docs
```

## Persistent data

All server data is stored in the Docker volume (`/var/lib/whisper` inside the container):

```
/var/lib/whisper/
├── models--Systran--faster-whisper-*/   # Cached Whisper model files (downloaded from HuggingFace)
├── .port                 # Active port (used by whisper_manage)
├── .model                # Active model name (used by whisper_manage)
└── .server_addr          # Cached server IP (used by whisper_manage)
```

Back up the Docker volume to preserve downloaded models. Models are large (145 MB – 3 GB) and can take several minutes to download on first start; preserving the volume avoids re-downloading on container recreation.

**Tip:** The `/var/lib/whisper` volume uses the same HuggingFace cache layout as `docker-whisper-live`'s `/var/lib/whisper-live` volume. If you have already downloaded a model with `docker-whisper-live`, you can bind-mount the same volume directory to avoid re-downloading.

## Managing the server

Use `whisper_manage` inside the running container to inspect and manage the server.

**Show server info:**

```bash
docker exec whisper whisper_manage --showinfo
```

**List available models:**

```bash
docker exec whisper whisper_manage --listmodels
```

**Pre-download a model:**

```bash
docker exec whisper whisper_manage --downloadmodel large-v3-turbo
```

## Switching models

To change the active model:

1. *(Optional but recommended)* Pre-download the new model while the server is running:
   ```bash
   docker exec whisper whisper_manage --downloadmodel large-v3-turbo
   ```

2. Update `WHISPER_MODEL` in your `whisper.env` file (or add `-e WHISPER_MODEL=large-v3-turbo` to your `docker run` command).

3. Restart the container:
   ```bash
   docker restart whisper
   ```

**Available models:**

| Model | Disk | RAM (approx) | Notes |
|---|---|---|---|
| `tiny` | ~75 MB | ~250 MB | Fastest; lower accuracy |
| `tiny.en` | ~75 MB | ~250 MB | English-only |
| `base` | ~145 MB | ~700 MB | Good balance — **default** |
| `base.en` | ~145 MB | ~700 MB | English-only |
| `small` | ~465 MB | ~1.5 GB | Better accuracy |
| `small.en` | ~465 MB | ~1.5 GB | English-only |
| `medium` | ~1.5 GB | ~5 GB | High accuracy |
| `medium.en` | ~1.5 GB | ~5 GB | English-only |
| `large-v1` | ~3 GB | ~10 GB | Older large model |
| `large-v2` | ~3 GB | ~10 GB | Very high accuracy |
| `large-v3` | ~3 GB | ~10 GB | Best accuracy |
| `large-v3-turbo` | ~1.6 GB | ~6 GB | Fast + high accuracy ⭐; transcription only |
| `turbo` | ~1.6 GB | ~6 GB | Alias for `large-v3-turbo`; transcription only |

> **Tip:** For transcription, `large-v3-turbo` is a faster alternative to `large-v3` on hardware with sufficient resources. For speech-to-English translation, choose a multilingual non-turbo model such as `base`, `small`, `medium`, or `large-v3`.

RAM figures are approximate and reflect INT8 quantization (default). Models are cached in the `/var/lib/whisper` Docker volume and only downloaded once.

## Securing your server

If your ScribeCrate server is reachable from the public internet — even briefly — apply at minimum these protections. Transcription is CPU/GPU-intensive, so an unauthenticated endpoint can be abused to burn your compute resources.

**1. Use an API key.** Fresh installs with a mounted `/var/lib/whisper` volume auto-generate an API key. Display it with `docker exec whisper whisper_manage --showkey`, or use `docker exec whisper whisper_manage --getkey` in scripts. Existing installs without a key remain open for backward compatibility; set `WHISPER_API_KEY` in your `env` file to enable authentication manually. All authenticated requests must include `Authorization: Bearer <key>`.

```bash
# Generate a 32-byte random key
openssl rand -hex 32
```

**2. Bind to localhost when fronted by a reverse proxy.** Replace `-p 9000:9000` with `-p 127.0.0.1:9000:9000` (or change `"9000:9000/tcp"` to `"127.0.0.1:9000:9000/tcp"` in `docker-compose.yml`) so the unencrypted port is not reachable directly from outside the host.

**3. Limit upload size.** The server rejects uploads above `WHISPER_MAX_UPLOAD_MB` (default `1024`). For internet-facing deployments, also configure your reverse proxy to reject oversized uploads (e.g. nginx `client_max_body_size 100M;`) before they reach the app.

**4. Mind the log level.** `WHISPER_LOG_LEVEL=DEBUG` may write transcript text to logs. Keep it at `INFO` or higher on shared systems.

**5. Enable CORS at the proxy if calling from a browser.** The server does not set `Access-Control-Allow-Origin` headers by default; add them at your reverse proxy if you intend to call the API directly from a web page on a different origin.

**6. Consider rate limiting.** Place a rate-limit (e.g. nginx `limit_req_zone`, Caddy `rate_limit`) in front of the server to cap concurrent transcriptions per client IP.

## Using a reverse proxy

For internet-facing deployments, place a reverse proxy in front of ScribeCrate to handle HTTPS termination. The server works without HTTPS on a local or trusted network, but HTTPS is recommended when the API endpoint is exposed to the internet.

Use one of the following addresses to reach the ScribeCrate container from your reverse proxy:

- **`whisper:9000`** — if your reverse proxy runs as a container in the **same Docker network** as ScribeCrate (e.g. defined in the same `docker-compose.yml`).
- **`127.0.0.1:9000`** — if your reverse proxy runs **on the host** and port `9000` is published (the default `docker-compose.yml` publishes it).

**Example with [Caddy](https://caddyserver.com/docs/) ([Docker image](https://hub.docker.com/_/caddy))** (automatic TLS via Let's Encrypt, reverse proxy in the same Docker network):

`Caddyfile`:
```
whisper.example.com {
  reverse_proxy whisper:9000
}
```

**Example with nginx** (reverse proxy on the host):

```nginx
server {
    listen 443 ssl;
    server_name whisper.example.com;

    ssl_certificate     /path/to/cert.pem;
    ssl_certificate_key /path/to/key.pem;

    # Audio files can be large — increase the upload limit as needed
    client_max_body_size 100M;

    location / {
        proxy_pass         http://127.0.0.1:9000;
        proxy_set_header   Host $host;
        proxy_set_header   X-Real-IP $remote_addr;
        proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_http_version 1.1;       # required for chunked streaming (SSE)
        proxy_read_timeout 300s;
    }
}
```

## Update Docker image

To update the Docker image and container, first [download](#download) the latest version:

```bash
docker pull hwdsl2/whisper-server
```

If the Docker image is already up to date, you should see:

```
Status: Image is up to date for hwdsl2/whisper-server:latest
```

Otherwise, it will download the latest version. Remove and re-create the container:

```bash
docker rm -f whisper
# Then re-run the docker run command from Quick start with the same volume and port.
```

Your downloaded models are preserved in the `whisper-data` volume.

## Using with other AI services

ScribeCrate can be used as the speech-to-text service in a broader self-hosted AI setup.

For full and lightweight Docker Compose stacks, manual `docker run` examples, and voice/RAG/MCP pipeline examples with SpeakCrate, EmbedCrate, GatewayCrate, InferCrate, ParseCrate, and UplinkCrate, see [Self-Hosted AI Stack](https://github.com/hwdsl2/self-hosted-ai-stack).

**Related AI services:**

- **Voice:** [ScribeCrate Live](https://github.com/hwdsl2/scribecrate-live), [SpeakCrate](https://github.com/hwdsl2/speakcrate)
- **Documents & search:** [ParseCrate](https://github.com/hwdsl2/parsecrate), [EmbedCrate](https://github.com/hwdsl2/embedcrate)
- **Models & gateways:** [InferCrate](https://github.com/hwdsl2/infercrate), [GatewayCrate](https://github.com/hwdsl2/gatewaycrate), [UplinkCrate](https://github.com/hwdsl2/uplinkcrate)

## Speaker diarization

Speaker diarization identifies *who* is speaking in each transcribed segment. It is a local extension powered by [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) using the pyannote segmentation-3.0 model exported to ONNX format.

**Enable diarization:**

```bash
# In your whisper.env:
WHISPER_DIARIZATION=true
```

ONNX models (~46 MB total with the default embedding model) are automatically downloaded on first use and cached in the `/var/lib/whisper` volume. To pre-download them:

```bash
docker exec whisper whisper_manage --downloaddiarize
```

**Output with diarization enabled:**

`verbose_json` adds a `speaker` field to each segment:

```json
{
  "segments": [
    {"id": 0, "start": 1.0, "end": 3.5, "text": "We should launch next week.", "speaker": "SPEAKER_00"},
    {"id": 1, "start": 4.0, "end": 6.2, "text": "I think QA needs two more days.", "speaker": "SPEAKER_01"}
  ]
}
```

`srt` and `vtt` prepend the speaker label:

```
1
00:00:01,000 --> 00:00:03,500
[SPEAKER_00] We should launch next week.

2
00:00:04,000 --> 00:00:06,200
[SPEAKER_01] I think QA needs two more days.
```

`text` format shows the speaker label on speaker changes:

```
[SPEAKER_00] We should launch next week.
[SPEAKER_01] I think QA needs two more days.
```

**Notes:**

> [!IMPORTANT]
> Diarization requires full audio analysis and is **not supported in streaming mode** (`stream=true`). If both are enabled, diarization is silently skipped.

- Set `WHISPER_DIARIZE_NUM_SPEAKERS` if you know the exact number of speakers for better accuracy.
- The diarization pipeline runs after transcription. Processing time depends on audio duration, hardware and thread settings, and can exceed transcription time.

**Diarization threads:** Both the segmentation and embedding models now inherit `WHISPER_THREADS` (normally `2`) instead of using one thread each. This changes CPU resource use for existing diarization-enabled deployments. Set `WHISPER_DIARIZE_THREADS=1` to retain the previous per-model thread setting, or choose another count for your CPU budget. Removing or emptying the option restores inheritance, not the previous one-thread default.

`WHISPER_DIARIZE_THREADS` accepts surrounding ASCII whitespace and at most one matching pair of outer quotes, like the repetition controls. Use ASCII decimal digits from `1` through `2147483647`, without signs or leading zeros. Invalid nonempty values stop startup before model loading, even when diarization is disabled. This option alone does not enable diarization.

This is not a process-wide thread limit. Other libraries and request workers can use additional threads, and more threads do not guarantee a speedup or identical output. Diarization remains CPU-based even with the `:cuda` image, and remains batch-only. Apply changes using the [environment-variable restart/recreation guidance](#environment-variables); keep model volumes when updating or rolling back.

**Speaker embedding model:** The default embedding model, `3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx`, is trained on Mandarin speech. On English recordings it can split one speaker into several labels. Set `WHISPER_DIARIZE_EMBEDDING_MODEL` to use another model from the sherpa-onnx [speaker-recongition-models](https://github.com/k2-fsa/sherpa-onnx/releases/tag/speaker-recongition-models) release, for example:

```bash
# In your whisper.env:
WHISPER_DIARIZE_EMBEDDING_MODEL=wespeaker_en_voxceleb_resnet34_LM.onnx
```

English-trained options include `wespeaker_en_voxceleb_resnet34_LM.onnx` (~27 MB) and `nemo_en_titanet_large.onnx` (~101 MB). Embedding file sizes vary by selection; these sizes exclude the shared segmentation model (~6 MB). No single model is best for every recording, so compare on your own audio. Use an exact, case-sensitive `.onnx` filename accepted by the maintained allowlist. Unknown nonempty values stop startup before model loading, even when diarization is disabled. The value accepts surrounding ASCII whitespace and at most one matching pair of outer quotes.

The selected model is downloaded on first use and cached in the `/var/lib/whisper` volume next to any previously used model. `whisper_manage --downloaddiarize` pre-downloads the model the container was started with. Clustering thresholds are model-specific: after switching, re-tune `WHISPER_DIARIZE_THRESHOLD` or set `WHISPER_DIARIZE_NUM_SPEAKERS`. Unset or empty keeps the default model, so existing cache filenames and thresholds are unchanged.

**CAM++ upgrades:** ScribeCrate keeps older files when it downloads a corrected CAM++ model. With `WHISPER_LOCAL_ONLY` set, it warns and uses a verified older copy if the corrected one is missing. Before going offline, prefetch the fix with `whisper_manage --downloaddiarize <filename>`. To roll back with CAM++ selected, the older image needs the original file at `/var/lib/whisper/<filename>`.

**Model verification:** Diarization ONNX models, including files already in the cache, are checked against pinned sizes and SHA-256 hashes when the pipeline loads. Matching cached files are reused without downloading again. An existing cache file that fails verification is preserved and identified in the logs. Move that file aside, then restart with downloads enabled to obtain a verified copy. Verification, download, or model-loading failures log a warning and disable diarization while transcription remains available. Newly downloaded models are verified before becoming cache files; incomplete or failed downloads are not used. Symbolic links to regular model files and to an existing segmentation directory are supported. Linked models must pass the same verification. Broken links and invalid targets are preserved and reported; repair them or move the cache entry aside before retrying.

When diarization is enabled and automatic downloads are permitted, container and Colab startup waits include time for both ONNX downloads and their retries. Whisper-only and offline startup use a five-minute window. Waiting stops early if the server process exits.

If you previously swapped weights under the default embedding filename, move them to their correct supported filename and select it explicitly. Restore or re-download the official default before switching back.

**Offline compatibility change:** `WHISPER_LOCAL_ONLY` now also prevents automatic diarization ONNX downloads, in addition to HuggingFace downloads. Pre-cache the segmentation model and the selected embedding model before enabling offline mode. Explicit `whisper_manage --downloaddiarize` prefetch still permits ONNX downloads. The Whisper `--downloadmodel` command retains its existing offline check. For example:

```bash
docker exec whisper whisper_manage --downloaddiarize wespeaker_en_voxceleb_resnet34_LM.onnx
```

Without an argument it uses the model saved at container startup, or the existing default when no saved selection exists. Pre-downloading does not change the active model. Apply selection changes using the environment-variable restart/recreation guidance and keep the model volume for rollback.

ScribeCrate uses pinned revisions of the sherpa-onnx maintainer's [embedding](https://huggingface.co/csukuangfj/speaker-embedding-models) and [segmentation](https://huggingface.co/csukuangfj/sherpa-onnx-pyannote-segmentation-3-0) models. Model weights have their own upstream licenses, separate from ScribeCrate's MIT license.

## Usage counts

This image uses public GitHub release asset download counts for anonymous, aggregate usage counts. Counts are approximate and are not unique users or active installs. The image does not send a telemetry payload or use a private collector. It only attempts the best-effort count after the server starts successfully with a mounted `/var/lib/whisper` volume, and again when that persistent install first runs a different image build. To opt out, set `WHISPER_DISABLE_USAGE_COUNTS=1`.

## Technical details

- Base image: `python:3.12-slim` for `:latest`; `nvidia/cuda` for `:cuda`
- Runtime: Python 3 (virtual environment at `/opt/venv`)
- STT engine: [faster-whisper](https://github.com/SYSTRAN/faster-whisper) with CTranslate2 (INT8 by default on CPU, FP16 on CUDA)
- API framework: [FastAPI](https://fastapi.tiangolo.com/) + [Uvicorn](https://www.uvicorn.org/)
- Audio decoding: [PyAV](https://github.com/PyAV-Org/PyAV) (bundled FFmpeg libraries)
- Data directory: `/var/lib/whisper` (Docker volume)
- Model storage: HuggingFace Hub format inside the volume — downloaded once, reused on restarts

## License

**Note:** The software components inside the pre-built image (such as faster-whisper and its dependencies) are under the respective licenses chosen by their respective copyright holders. As for any pre-built image usage, it is the image user's responsibility to ensure that any use of this image complies with any relevant licenses for all software contained within.

Copyright (C) 2026 Lin Song   
This work is licensed under the [MIT License](https://opensource.org/licenses/MIT).

**faster-whisper** is Copyright (C) SYSTRAN, and is distributed under the [MIT License](https://github.com/SYSTRAN/faster-whisper/blob/master/LICENSE).

ScribeCrate is an independent server using Whisper models and is not affiliated with, endorsed by, or sponsored by OpenAI or SYSTRAN.
