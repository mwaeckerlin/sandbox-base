# SSH sandbox base

**Give coding agents a shared Ubuntu toolchain over SSH.**

[mwaeckerlin/sandbox-base] provides development tools, key-only SSH, a Docker client and the coding agent [OpenCode] for interactive sandboxes. The agent stacks [mwaeckerlin/hermes] and [mwaeckerlin/openclaw] derive their sandboxes from this image.

Compilers, language runtimes, LaTeX, office, media and OCR tools are installed in this shared image. Derived sandboxes inherit the same tool versions and add their own entrypoint and skills.

All features are listed in [FEATURES.md](FEATURES.md), all tests in [TESTS.md](TESTS.md).

## Image authors

The image is a base for derived sandboxes and ships no entrypoint of its own. A derived image adds its skills and an entrypoint that installs the user's authorized SSH key and starts `sshd`, as hermes and openclaw do. It builds on [mwaeckerlin/ubuntu-base].

### Derived image

```dockerfile
FROM mwaeckerlin/sandbox-base
ENV CONTAINERNAME="my-sandbox"
ADD files/my-entrypoint.sh /entrypoint.sh
ENTRYPOINT ["/entrypoint.sh"]
```

The entrypoint typically writes the authorized key, publishes selected variables (e.g. `DOCKER_HOST`) to `/etc/environment` for SSH sessions and ends with `exec /usr/sbin/sshd -D -e`.

For docker-in-docker, run a [mwaeckerlin/dockindock] service on a shared isolated network and set `DOCKER_HOST=tcp://<service>:<port>`, as the hermes and openclaw compose files do.

### OpenCode

The image carries [OpenCode], the coding agent, as the command `opencode`. It runs on the agent's checkout with this toolset and the agent's Docker. The wrapper generates gateway configuration when `OPENCODE_GATEWAY_URL` is non-empty and `OPENCODE_CONFIG_CONTENT` is empty. A non-empty `OPENCODE_CONFIG_CONTENT` takes precedence and is passed through unchanged; without a gateway URL, OpenCode uses its own configuration.

| Variable | Meaning |
| --- | --- |
| `OPENCODE_CONFIG_CONTENT` | Existing OpenCode configuration; a non-empty value disables the wrapper's configuration generation, including its gateway and provider settings |
| `OPENCODE_GATEWAY_URL` | Gateway that adds the keys on the way to LiteLLM and Hindsight, such as an instance of `mwaeckerlin/opencode:gateway`; without it OpenCode runs with its own configuration |
| `OPENCODE_MODELS` | Comma separated model names of LiteLLM; the first is the default |
| `OPENCODE_SMALL_MODEL` | Model name of LiteLLM for small tasks such as session titles; empty leaves the choice to OpenCode |
| `HINDSIGHT_SHARED_BANK` | Memory bank shared by all agents, MCP server `hindsight-shared`; empty: none |
| `HINDSIGHT_OWN_BANK` | Memory bank of this agent alone, MCP server `hindsight-own`; empty: none. `github`, `gitea` and `gitlab` stop the start, because the gateway forwards these paths to the forges |
| `OPENCODE_GATEWAY_MCP_SERVERS` | Comma separated MCP servers of the forges that the gateway forwards, any of `github`, `gitea` and `gitlab`; each becomes the MCP server of that name at `<gateway>/mcp/<name>`; empty: none. Another name stops the start |

The generated gateway configuration contains placeholders for credentials; the gateway supplies the real keys and tokens. It enables only LiteLLM (`enabled_providers`), so that configuration offers no OpenCode Zen models or other direct providers. An existing `OPENCODE_CONFIG_CONTENT` can contain its own credentials, providers and network destinations; setting the gateway URL does not override it. `opencode --print-config` prints the effective configuration content. A derived image publishes these variables to `/etc/environment`, so that they reach the SSH session. The image disables OpenCode updates, model-list downloads and language-server downloads; a new release arrives with the next image build.

### Security trade-offs

- The shipped `sshd_config` disables password authentication, keyboard-interactive authentication and root login. The runtime user logs in with the provisioned public key.
- The image runs as `root` so the entrypoint can provision that key and start `sshd`. Interactive sessions run as the unprivileged runtime user.
- The sandbox contains a Docker client. A separate rootless [mwaeckerlin/dockindock] daemon on an isolated network provides the Docker API.
- When the wrapper generates gateway configuration, the gateway adds the LiteLLM and Hindsight credentials and the generated content contains placeholders. A supplied `OPENCODE_CONFIG_CONTENT` retains its own credential and provider settings.

## Development

`npm test` runs the docs contract (every feature in [FEATURES.md](FEATURES.md) has a test in [TESTS.md](TESTS.md), no skipped tests), the pipeline contract (no npm script of the tests builds an image), the config contract (toolset spot checks, effective sshd hardening, docker client, OpenCode and its configuration, drop-in contract) and an end to end test that starts the real sshd, logs in with a freshly generated key, executes the toolchain through the SSH session and lets OpenCode answer a prompt through a real LiteLLM with a mock model:

```bash
npm test
```

A red group does not stop the groups after it. `npm test -- --list` prints the groups in their order (`docs`, `pipeline`, `contract`, `e2e`), and `npm test -- --from <group> --to <group>` runs a part of them, both named groups included, such as the rest of a run that was interrupted:

```bash
npm test -- --from contract
```

[mwaeckerlin/sandbox-base]: https://hub.docker.com/r/mwaeckerlin/sandbox-base "get the image from docker hub"
[mwaeckerlin/hermes]: https://github.com/mwaeckerlin/hermes
[mwaeckerlin/openclaw]: https://github.com/mwaeckerlin/openclaw
[mwaeckerlin/ubuntu-base]: https://github.com/mwaeckerlin/ubuntu-base
[mwaeckerlin/dockindock]: https://github.com/mwaeckerlin/dockindock
[OpenCode]: https://opencode.ai
