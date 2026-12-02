# Tests

Register of all tests, grouped by kind and sorted by the [FEATURES.md](FEATURES.md) number each test covers. `npm test` runs the groups `docs`, `pipeline`, `contract`, `ownership`, `helpers` and `e2e` in this order, each also on its own as `npm run test:<group>`; a red group does not stop the groups after it, none depends on another, and `npm test -- --from <group> --to <group>` runs a part of them, both included. The guard `tests/docs-contract.sh` fails when a feature has no test entry here or when any test carries a skip/xfail marker — tests are never skipped.

## End-to-end

The suite starts the real sshd and exercises the image through an SSH session.

- **F1** `tests/run-e2e.sh` › SSH-E2E-OK — the toolchain (docker client, compose, git, python, node, gcc, latex, jq) runs inside a real SSH session.
- **F2** `tests/run-e2e.sh` › SSH-E2E-OK — login works with a freshly generated key as the unprivileged user; the whole flow (authorized key → sshd → session) is the real delivery path.
- **F3** `tests/run-e2e.sh` › SSH-E2E-OK — `docker --version` and `docker compose version` answer inside the SSH session.
- **F6** `tests/run-e2e.sh` › OpenCode answers through LiteLLM — in the same SSH session, `opencode run "Say hello"` with `OPENCODE_GATEWAY_URL` pointing at a real LiteLLM with a mock model prints the answer of the mock model.
- **F6** `tests/run-e2e.sh` › opencode models lists LiteLLM alone — in the same SSH session, `opencode models` lists `litellm/test-model` and no model of another provider, such as those of OpenCode Zen.

## Image contract

- **F1** `tests/config-contract.sh` › tools_dev, tools_lang, tools_media, tools_latex, tools_utils, tools_db, inventory_file — one spot check per package set plus the inventory.
- **F2** `tests/config-contract.sh` › sshd_present, sshd_no_password, sshd_no_root, sshd_pubkey, ssh_dir — the hardening directives are effective in the shipped `sshd_config` and `~/.ssh` is prepared.
- **F3** `tests/config-contract.sh` › docker_client, compose_plugin, docker_group — client, plugin and group membership.
- **F6** `tests/config-contract.sh` › opencode_runs, opencode_no_update, opencode_config_through_gateway, opencode_litellm_the_only_provider, opencode_small_model, opencode_no_small_model_by_default, opencode_no_memory_without_banks, opencode_without_gateway_own_config, opencode_invalid_bank_refused, opencode_invalid_gateway_refused — the binary runs, updates and downloads are off, the configuration names the gateway, LiteLLM as the only enabled provider, the models, the default model, the small model only when one is named and among the models, both memory banks and only the placeholder for the key, no memory bank is configured when none is named, no configuration is written without a gateway, and a bank id or a gateway address that would change the target is refused.
- **F7** `tests/config-contract.sh` › opencode_gateway_mcp_servers, opencode_gateway_mcp_gitlab_alone, opencode_no_gateway_mcp_by_default, opencode_unknown_gateway_mcp_refused, opencode_bank_named_like_a_forge_refused — `github` and `gitea`, given with spaces, twice and with an empty entry, become the remote MCP servers `github` and `gitea` at the gateway's `/mcp/github` and `/mcp/gitea` with the placeholder alone, beside the memory bank; `gitlab` alone becomes the one MCP server; without the setting none is configured; `bitbucket`, `github gitea`, `*` and `GitHub` and a memory bank called `github`, `gitea` or `gitlab` stop the start with a message that names them.
- **F4** `tests/config-contract.sh` › environment_file, port_22_exposed, healthcheck_defined — the drop-in contract for derived images.

## Workflow contract

- **F5** `tests/pipeline-contract.sh` › test_reads_built_image — no npm script named `test` or `test:*`, no pre or post script and no script they call with `npm run` builds an image, so the test step of the pipeline tests the image of its build step (regression: `npm run build` inside `test:contract` built the image a second time and resolved its parent images again).
- **F5** `tests/workflow-contract.sh` of `mwaeckerlin/scratch` — the reusable workflow selects exactly the images a repository publishes; this repository calls it from `.github/workflows/docker.yml`.

## Runner contracts

These contracts check the test tools with synthetic Docker results; they do not replace the real image and E2E checks. Run them with `npm run test:ownership`.

### Stack cleanup

- `tests/stack-ownership.sh` checks the actual runner and cleanup helpers with a fake Docker command. Failed container, volume or network listings, foreign owners, missing owner labels and mixed ownership leave the stack untouched. The volume/network cases include stacks with no containers and a successful cleanup control for owned resources. A held lock prevents a second invocation from changing the stack.
- `tests/stack-ownership.sh` checks that failed initial cleanup stops startup, successful cleanup preserves a successful result, failed final cleanup makes a successful run fail, and an existing failure keeps its exit status. Image lookup failure is distinct from a successful empty listing; cleanup removes only the test image tags it owns.

### Private image checks

- `tests/private-image.sh` builds the product under a private tag derived from the checkout path and holds a lock from build through contract execution and cleanup. Contract commands inspect, create and run that tag. The ownership suite checks the selected image identity, cleanup failures and lock contention; the E2E stack uses its own private images.
- `a_failed_build_that_created_the_tag_removes_it` and `a_failed_lookup_before_the_build_builds_nothing` check registration of the attempted tag before the build. `a_tag_that_existed_before_with_the_same_id_stays` and `a_tag_that_the_build_changed_is_removed` distinguish an unchanged pre-existing image from a tag changed by the build.
- `every_transient_container_carries_the_owner_the_machine_and_the_run_label` checks container commands in the configuration contract. `a_signal_during_the_contract_removes_the_containers_of_the_run_by_label_and_id_and_the_image` checks that cleanup selects the invocation's containers by their unique run label and removes them by full container ID, then removes the private image.
- `a_failed_lookup_at_the_cleanup_fails_a_green_script_and_removes_nothing` and `a_failed_lookup_at_the_cleanup_keeps_the_status_of_a_red_script` check lookup failures and result preservation. `a_sweep_that_cannot_list_the_containers_fails_a_green_script` and `a_sweep_whose_removal_fails_fails_a_green_script` cover failed container listing and removal.
- `a_signal_during_the_build_removes_the_private_image_and_keeps_the_status` checks TERM during a running build. `a_second_signal_during_the_cleanup_does_not_end_it_and_keeps_the_lock_and_the_status` uses nested timeouts to send TERM during a contract and another TERM during removal. It requires completed removal, the image lock held before and after the second signal, the lock free afterwards and exit `143`.
- `an_int_during_the_build_removes_the_private_image_and_exits_with_130` and `an_int_during_the_contract_removes_the_containers_of_the_run_and_the_image_and_exits_with_130` require exit `130` and private-image cleanup after INT during a build or a selected `--entrypoint` probe. The contract case also requires a sweep by the invocation's label and removal by full container ID.
- `a_second_int_during_the_cleanup_does_not_end_it_and_keeps_the_lock_and_the_status` sends INT during a contract and another INT during removal. It requires completed removal, the image lock held before and after the second INT, the lock free afterwards and exit `130`.
- `a_foreign_tag_of_the_same_family_is_neither_looked_up_nor_removed_while_the_own_tag_is_removed` retains the synthetic `:check-0000beef` tag, records no lookup or removal of that reference and requires removal of the invocation's own private tag.

The private-image handlers exit `130` for INT and `143` for TERM after the running foreground command returns. Cleanup ignores both signals until it finishes. The signal cases exercise TERM and INT with synthetic Docker commands. Image lookup or removal during the controlled build delay leaves an `early` marker and fails the case. The contract cases require the delayed probe's start marker; a container sweep before its `FAKE_RUN_DONE` marker also fails. Each `_wrapped` invocation uses a separate lock directory.

### Helper users

- `tests/helper-user-contract.sh`, run by `npm run test:helpers`, checks helper Dockerfiles and configured Compose user values, including an explicit root override of an otherwise unprivileged image. The SSH client fixture runs without root.

### Group selection and startup

- The ownership contract invokes `tests/run-all.sh` with fake npm. It checks the group list (`docs`, `pipeline`, `contract`, `ownership`, `helpers`, `e2e`), inclusive ranges, continuation after a failed group and the final result. A missing value after `--from` or `--to` exits `2` with a diagnostic before any group starts.

- `tests/stack-ownership.sh`: `runner_starts_no_test_when_the_stack_build_fails_and_removes_only_its_own` and `runner_starts_no_test_when_the_stack_up_fails_and_removes_only_its_own` check that failed build or startup prevents the SSH client from running and still cleans up the owned stack. `run_all_runs_every_group_after_a_failed_contract_group_and_ends_red`, `run_all_runs_every_group_after_a_failed_e2e_group_and_ends_red` and `run_all_ends_green_when_every_group_is_green` check group continuation and the actual final exit status.

Run the full regression with `npm test`; individual groups have their own package.json scripts.
