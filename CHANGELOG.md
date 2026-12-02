- 2026-12-01 **1.0.12**
    - `npm test` no longer builds the product image before its checks, which build their own private test image; the extra build resolved the parent images again and could build the whole image a second time in the pipeline

- 2026-12-01 **1.0.11**
    - Runner contracts now cover INT during builds and probes, repeated INT during cleanup and preservation of an unrelated private tag. The signal checks also detect cleanup during their simulated command delay.

- 2026-12-01 **1.0.10**
    - Private-image cleanup records attempted tags before building, preserves unchanged pre-existing images and removes containers by run label and full ID. Lookup or removal failures make a successful check fail.
    - Private-image checks preserve INT status `130` and TERM status `143` through cleanup. Cleanup keeps its lock and finishes despite repeated signals; contract cases exercise TERM during builds, checks and removal.

- 2026-12-01 **1.0.9**
    - Test cleanup also verifies ownership of idle volumes and networks. Resources without matching ownership are retained and make the test run fail.
    - Failed E2E builds and startup now stop before any client test and retain checked cleanup. Runner contracts cover these failures and verify continuation after a failed group with the final success or failure status.

- 2026-12-01 **1.0.8**
    - Test runners use private image tags and ownership-checked stacks, preserve foreign resources and report cleanup failures. The SSH fixture runs without root. Runner options without a group fail promptly; the group list, inclusive ranges and continuation after failures have direct contract checks.

- 2026-12-01 **1.0.7**
    - A push never cancels a run that a person started by hand

- 2026-12-01 **1.0.6**
    - A push cancels the running pipeline of an earlier commit of the same branch

- 2026-12-01 **1.0.5**
    - Documentation separates derived image configuration, gateway credentials and development, and explains which user starts SSH and which user runs interactive sessions

- 2026-11-03 **1.0.4**
    - Fix: with the gateway, OpenCode offers the models of LiteLLM alone; the models of OpenCode Zen no longer stand in the model list, and no model call leaves the sandbox past the gateway
    - New: `OPENCODE_GATEWAY_MCP_SERVERS` connects OpenCode with the MCP servers of GitHub, Gitea and GitLab through the gateway, which holds their tokens; a memory bank can no longer be called `github`, `gitea` or `gitlab`
    - Tests: a red test group no longer stops the groups after it, and `npm test -- --from <group> --to <group>` runs a part of them

- 2026-10-27 **1.0.3**
    - New: `OPENCODE_SMALL_MODEL` names the model of LiteLLM that OpenCode uses for small tasks such as session titles; without it OpenCode chooses as before

- 2026-10-27 **1.0.2**
    - The sandbox carries OpenCode, the coding agent, as `opencode`; with `OPENCODE_GATEWAY_URL` it reaches the models of LiteLLM and the Hindsight memory banks through a gateway that adds the keys, so the agent works on its own checkout without a key in the sandbox

- 2026-09-26 **1.0.1**
    - The image is published for amd64 and arm64 under one tag, built, tested and published automatically on every change and every week

- 2026-07-28 **1.0.0**
    - Initial release: the shared base for the hermes and openclaw SSH sandboxes
        - complete development toolset (compilers, language runtimes, media/LaTeX/office/OCR tools, network and database clients) with a package inventory in the image
        - hardened SSH daemon (key-only, no root login) and prepared runtime user
        - docker client and compose plugin for a docker-in-docker service such as mwaeckerlin/dockindock
    - Test suite: config contract (toolset, effective sshd hardening, docker client, drop-in contract) and an end to end test that logs in through real SSH and runs the toolchain
    - Feature and test registers (FEATURES.md, TESTS.md) with an automatic guard: every feature must have a test, and no test may be skipped
