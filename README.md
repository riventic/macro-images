# macro-images

**Unofficial** container images of [Macro](https://github.com/macro-inc/macro) (`macro-inc/macro`), built from an upstream release tag or branch commit (§What a build takes) on GitHub-hosted runners and published to `ghcr.io/riventic/macro-*`.

Not affiliated with or endorsed by Macro. Upstream does not publish server images yet ([macro-inc/macro#6447](https://github.com/macro-inc/macro/issues/6447)). Delete this repo once official images exist.

## What this repo holds

- Build workflows, Dockerfiles and a small set of source patches (§Patches). No Macro source is copied here — each build checks out `macro-inc/macro` at one exact commit.
- Every image carries the label `org.opencontainers.image.source` + `org.opencontainers.image.revision` naming the upstream commit it was built from (AGPL-3.0 §6: corresponding source). `macro-services` and `macro-transcriber` also carry `ai.riventic.macro-images.revision`: the commit of this repo whose patches (`patches/services/`, `patches/transcriber/`) were applied on top.

## Patches

`patches/services/*.patch` are applied with `git apply` to the upstream checkout before `cargo build`, `patches/web/*.patch` before the web build, and `patches/transcriber/*.patch` to `services/transcription_service/` before the `macro-transcriber` build, each in file-name order. The patches fit the upstream version in `upstream.conf` only: a build of another tag or commit needs them ported first. A patch that does not apply fails the build; fix or drop it, never skip it. Only `macro-services`, `macro-web` and `macro-transcriber` are patched.

| Patch | Why |
|---|---|
| `0001-local-aws-env-credentials.patch` | In `ENVIRONMENT=local`, upstream `macro_aws_config::local_aws_config` signs every AWS request with the SDK's public test key (`ANOTREAL`). LocalStack accepts any key; an S3 that checks signatures (SeaweedFS) rejects all of them, and accepting the test key would let anyone who reaches the S3 endpoint sign requests, because its secret is published. The patch signs with `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` when they are set, else with the test key as before. |
| `0002-optional-llm-providers-melious.patch` | Upstream's agent router requires `CEREBRAS_API_KEY` and `FIREWORK_API_KEY` and panics without them, and offers only its static model list. The patch makes Cerebras and Fireworks optional (registered only when their key is set; `agent_harness_service` still exits at start without `FIREWORK_API_KEY` and `CAPSOLVER_API_KEY`, for its CAPTCHA solving), adds Melious (`MELIOUS_API_KEY`, `MELIOUS_BASE_URL`) as an OpenAI-compatible provider, and reads the Melious models from `MELIOUS_MODELS` (one `<id> <context window> <0\|1 images>` line per model). The model picker offers a provider's models only when its key is set. |
| `0003-local-document-content-signed.patch` | In local mode, upstream returns document content URLs (`/documents/{id}/location`, `/export`, Office export) as the bare CloudFront distribution URL with no signature, which only an S3 without access checks (LocalStack) serves. SeaweedFS answers `AccessDenied`. The same holds for `location_v3`, the route the web app reads (`documents_core` `make_presigned_url`, which also serves agent tools), for its DOCX parts, which upstream always CloudFront-signs, and for the live Office export (DOCX, XLSX, PPTX). The patch returns an S3-presigned GET for the document storage bucket in local mode on all of these paths (in `documents_core`: when upstream's `DocumentUrlSigningMode` does not sign), as upstream already does for call recordings. Outside local mode nothing changes. |
| `0004-task-dedup-provider-melious.patch` | Task duplicate detection (`findSimilar`, the new-task duplicate check) is hardwired to OpenAI `text-embedding-3-small` and Cohere rerank. The patch adds `TASK_DEDUP_PROVIDER` = `openai` (default, upstream) \| `melious`. `melious` embeds with `qwen3-embedding-8b` at 1536 dimensions (the pgvector column width) and reranks with `qwen3-reranker-4b` on Melious' Cohere-compatible `/rerank`, with `MELIOUS_API_KEY` / `MELIOUS_BASE_URL`; a missing key fails the start. The backfill tool `backfill_task_embeddings` uses the same switch and, in local mode, `DATABASE_URL` instead of the port that Docker publishes, and accepts a lexical service URL override (upstream refuses one). `COHERE_API_KEY` and `OPENAI_API_KEY` stay required by the config loader; with `melious` any placeholder works. The score floors (`min_vector_similarity`, `min_rerank_score`) are upstream's, tuned on OpenAI + Cohere. Embeddings from two models do not compare and the rows do not record the model: change the provider only with `backfill_task_embeddings --env local --execute --yes --clear`, then a run without `--clear`. Without `--execute` the tool only counts. `--force` alone leaves old rows of tasks it cannot embed. |
| `web/0001-summary-unavailable.patch` | An archived call with transcript text can have no AI summary. Show this state until a summary arrives. The API has no pending flag. |
| `0005-call-recording-endpoint-summary-model.patch` | Call recording and summary. Upstream sends LiveKit egress an S3 upload with bucket, region and keys only, and the request replaces the egress config file s3 block, so the upload goes to AWS. `CALL_RECORDING_S3_ENDPOINT` (optional) adds the endpoint and path-style addressing, which an S3-compatible store (SeaweedFS) needs. `CALL_SUMMARY_MODEL` (optional) is the routing id of the model for the call summary, the call name and the speaker names (e.g. `melious/glm-5.3-flash`); unset or empty is upstream's Sonnet 4.6, with upstream's lazy router. A set id that routes to no registered provider fails the start: upstream's router would fall back to its default model without an error. |
| `0006-command-k-activity-summary-model.patch` | Command K and the agent-session activity summary. Upstream hardcodes `fireworks/nemotron-lightning-3p5-30b-a3b` for Command K extraction (fields, dates, thread due dates) and the activity summary line. `UNIVERSAL_INPUT_MODEL` and `ACTIVITY_SUMMARY_MODEL` (optional) are the routing ids that replace it (e.g. `melious/glm-5.3-flash`); unset or empty is upstream's model. The agent harness refuses to start when either id routes to no registered provider: upstream's router would fall back to its default model without an error. Both calls keep upstream's parameters (`reasoning_effort: "none"`, strict JSON schema for Command K). |
| `0007-imap-allowed-domains-internal-connect.patch` | IMAP mailboxes. Upstream gates IMAP connections on the PostHog flag `enable-imap-connections`, so without a PostHog key nobody can connect one. `IMAP_ALLOWED_DOMAINS` (optional, comma-separated email domains) replaces that flag: a user whose sign-in address is at a listed domain gets the IMAP option, and discover and connect refuse any address outside the list (403 `forbidden`). Unset or blank is upstream's flag. `POST /email/links/imap` also admits the internal API key (`x-internal-auth-key` + `x-internal-macro-user-id`), but only to connect that user's own sign-in address; the stored user names the owner and its FusionAuth id. Upstream refuses every non-session caller there. Used by company-macro's mailbox provisioning job. |
| `0008-sqs-all-message-attributes.patch` | `sqs_worker` asks SQS for the message attributes `*`. SQS documents `All` and `.*`; ElasticMQ returns no attributes for `*` (checked on 1.7.1). A consumer that needs one then drops its message: the delete worker never removes a document that a user deleted for good. The patch asks for `All`. Same fix as [RedBeards-de/macro@4824521](https://github.com/RedBeards-de/macro/commit/482452172d). |
| `0009-notification-email-smtp.patch` | The notification service sends email (digests) through SES only, also in local mode, where `authentication_service` already uses SMTP. Without an SES endpoint every email fails and SQS delivers it again without end. The patch uses the shared `ses_client` SMTP transport when `SMTP_HOST` is set (HTML body only: no reply-to address, no plain-text part) and lets that client parse a named sender (`"Name (via Macro)" <address>`). |
| `0010-crm-entity-mention-source.patch` | Entity mentions (links between two items). `POST /channels/mentions` accepts only a `document` as the source and answers 400 `invalid source entity type` for every other type, so a CRM company or contact cannot link to another item. The patch also accepts `crm_company` and `crm_contact`, on create and delete. It requires `edit` access to that record through `entity_access`, as the CRM routes do (team membership with CRM access, private and hidden records), and resolves the old id of a merged record first. `GET /channels/attachments/{type}/{id}/references` lists a CRM source only for a user who can view it. Links that start at a merged record stay listed: their access is checked on the record it was merged into. Not covered: a delete of a CRM record does not remove its links, and the web app lists such a reference but does not open it. |
| `transcriber/0001-on-prem-stt-sidecar.patch` | Upstream's transcription agent uses LiveKit Cloud inference (AssemblyAI), so call audio leaves the host. The patch replaces it with `onprem_stt.SpeechSidecarSTT`: Silero VAD cuts each participant's audio into utterances, and each utterance goes as one WAV to a faster-whisper sidecar's `POST /transcribe` at `SPEECH_SERVICE_URL` (required). Each final transcript carries one timed word spanning the utterance (VAD offsets), the shape the agent reads to place a segment on the call timeline. The patch drops upstream's speech-onset start correction: without interim transcripts a turn's text arrives only after decoding, by when the next turn may have started, and the turn would take that turn's onset; the VAD offsets need no correction. A refused or failed utterance is logged and skipped, with no retry (the sidecar keeps decoding a timed-out request) and without the unrecoverable STT error that would close the participant's session. Utterances over 59 s are cut to 59 s (the sidecar refuses over 60 s); VAD segments under 0.25 s are not sent. `SPEECH_SERVICE_URL` is read in `prewarm`, because the image build imports `transcriber.py`. Lost against AssemblyAI: interim transcripts and the last utterance of a participant who leaves mid-decode. Pins `httpx` and `python-dotenv` exactly. |
| `transcriber/0002-concurrent-speakers.patch` | Egress records the room. Disable agent recordings so speakers joining together can each start a session. |

A patch changes the binaries of a tag that already has an image, so the daily build does not pick it up: run the workflow with the same `kind` and `ref` (for a branch: `main@<sha>`) and `force=services` (or `force=transcriber` for a transcriber patch). That overwrites the tag, so deployments must pin by digest (they do).

## Images

All tagged with the upstream release tag (`v2026.10.26.1`, …) or, for a branch, `<branch>-<commit date>-<sha>` (`main-20261214-2d86135ba2`). Pin by digest.

| Image | Content | Built from |
|---|---|---|
| `macro-services` | every Rust service binary in `/app/out/`; run one per container with `command: ["/app/out/<binary>"]` | `cargo build --release` on the runner + `images/services/Dockerfile` |
| `macro-web` | web app bundle, served by nginx under `/app/` on `:8080` | `bun run build` + `images/web/Dockerfile` |
| `macro-websocket-service` | websocket service | upstream `docker/websocket-service.Dockerfile`, unchanged |
| `macro-sync-service` | sync service (Rust → wasm, run by wrangler/workerd) | upstream `docker/sync-service.Dockerfile`, unchanged |
| `macro-lexical-service` | lexical document service | upstream `docker/lexical-service.Dockerfile`, unchanged |
| `macro-init` | one-shot setup: `migrate`, `opensearch`, `kafka-topics`, `version` (see `macro-init help`) | `sqlx-cli` 0.8.6 + upstream files at the tag + `images/init/Dockerfile` |
| `macro-opensearch` | OpenSearch 3.5.0 with the `analysis-icu` plugin (upstream `infra/local/opensearch`) | `images/opensearch/Dockerfile` |
| `macro-transcriber` | LiveKit agent `macro-transcriber`: per-participant call transcription, on-prem STT (patch `transcriber/0001`) | upstream `services/transcription_service/Dockerfile` with the patch applied |
| `macro-ai-editing-worker` | AI document editing: reads and edits document markdown through the sync service (wrangler/workerd, `:8933`) | bundle of upstream `ai-editing-worker` + `images/ai-editing/Dockerfile` |

`macro-init` contents: `/macro/migrations` (`crates/macro_db/macro_db_client/migrations`), `/macro/opensearch-helpers` (`infra/stacks/opensearch/helpers`), `/macro/kafka-topics.json` (`.github/kafka-cluster-topics.json`), `/macro/fusionauth/templates` (`infra/stacks/fusionauth-instance/templates`). It does not create Kafka topics, S3 buckets, SQS queues, DynamoDB tables, KMS keys or the FusionAuth kickstart: those depend on the backends a deployment chooses. Upstream's list of AWS resources: `tooling/xtask/crates/xtask_local/src/local/resources.rs` + `localstack.rs`.

Binaries in `macro-services`: `agent_harness_service`, `authentication_service`, `calendar_service`, `connection_gateway_service`, `contacts_service`, `document_storage_service`, `document_upload_finalizer_local_worker`, `email_service`, `event_stream_service`, `image_proxy_service`, `notification_service`, `pubsub_workers`, `search_processing_service`, `slack_import_worker`, `static_file_service`, `unfurl_service`, plus the one-shot `backfill_task_embeddings` (patch 0004). Production features only — upstream's local-only `return_passwordless_code` / `no_rate_limit` are not enabled.

## What a build takes

`upstream.conf` holds the choice; a manual run can override it with `kind` + `ref`.

| `UPSTREAM_KIND` | `UPSTREAM_REF` | Builds |
|---|---|---|
| `tag` | `latest` | newest upstream release |
| `tag` | `v2026.12.12.0` | that release |
| `branch` | `main` | newest commit of the branch |
| `branch` | `main@<sha>` | that commit (40 characters); it must be on the branch |

`latest` can be old code: since 2026-12-09 upstream develops in a private repository, and the public tags `v2026.12.10.2` to `v2026.12.18.0` all point to the same commit. `main` gets the code later, in bulk pushes.

## How a build runs

`.github/workflows/build.yml` — manual (`workflow_dispatch`, optional `kind` + `ref`, `force`) or daily (`upstream.conf`). Images are built per group — `services`, `web`, `node` (the three upstream Dockerfiles), `init`, `opensearch`, `transcriber`, `ai-editing` — and a group is built only when one of its images is missing for the tag. `force` names groups to rebuild anyway (`init,web`, or `all`).

| Job | Token | Does |
|---|---|---|
| `resolve` | `contents: read`, `packages: read` | tag or branch → commit SHA (`scripts/resolve-upstream.sh`); lists the groups to build |
| `services-build` | `contents: read` | one job per binary (matrix; one 16 GB runner each, shared crates through sccache on the Actions cache), uploads the binary and its `cargo --timings` report (`services-cargo-timings-<bin>`, 30 days) |
| `services-test` | `contents: read` | unit tests of the patched crates; crates whose tests need a database are left out whole (list in `build.yml`); `services-image` waits for it |
| `services-image` | `packages: write` | packages the artifact, checks every binary's shared libraries, pushes |
| `node-images` | `packages: write` | builds upstream Dockerfiles in BuildKit, pushes |
| `web-build` | `contents: read` | builds the bundle, uploads an artifact |
| `web-image` | `packages: write` | packages the artifact, pushes |
| `init-build` | `contents: read` | builds `sqlx-cli`, stages upstream files, uploads an artifact |
| `init-image` | `packages: write` | packages the artifact, runs the migrations twice against an empty Postgres, pushes |
| `opensearch-image` | `packages: write` | builds stock OpenSearch + `analysis-icu`, checks the plugin is listed, pushes (runs no upstream Macro code) |
| `transcriber-image` | `packages: write` | applies `patches/transcriber/`, builds the upstream Dockerfile in BuildKit, checks the agent imports and runs its unit tests, pushes |
| `ai-editing-image` | `packages: write` | bundles the upstream worker in BuildKit, reads and edits a document against the sync and lexical images of the same tag, pushes |

Jobs that run upstream code (`build.rs`, install scripts) never hold a write token. Write jobs run upstream code only inside BuildKit containers, which cannot read the runner's registry login.

## Not built yet

| Component | Why |
|---|---|
| `analytics-proxy` | upstream Dockerfile is dev-only: it bind-mounts the source tree at runtime. Needs a self-contained Dockerfile. |
| `code_execution_service` | runs agent code in bubblewrap sandboxes and needs a privileged container. Set `CODE_EXECUTION_RUNNER=in_process` on `agent_harness_service` instead (Deno in the harness, `ENVIRONMENT=local` only). Unset is `remote`: without the service every code run fails |
| `convert_service` | needs LibreOffice bindings; not in upstream's local stack |
| `document_cognition_service`, `search_upload_worker`, `scheduled_action_service`, agent trigger | not in upstream's local stack inventory; check how production runs them |

## Open points

- The compile cache (sccache) is shared by all builds of a git ref here. Upstream code of an unreviewed `main` build can write to it, and a later reviewed build reads it. Clear the Actions cache before the reviewed build if an unreviewed commit ran on the same ref.
- `macro-web` uses upstream's static-build env (`MODE=development`, `VITE_LOCAL_BACKEND_ORIGIN=same-origin`), which keeps `import.meta.env.DEV` true in the bundle. Check which dev-only paths that enables before production use.
- `macro-web` reads feature flags from `GET /flagpig/api/flags` on its own origin (`{"flags": {"<key>": true}}`, keys in upstream's `feature-flags.json`). The proxy in front must answer it; a missing key is off, and without an answer every flag is off. Point the services at the same answer with `FEATURE_FLAGS_SOURCE=flagpig` and `OVERRIDE_FLAG_PIG_URL=<origin>` (they always ask `<origin>/api/flags` and drop any path, so that origin must answer this path too; only with `ENVIRONMENT=local`).
- `agent_harness_service` sandboxes: upstream's local stack runs them on the host Docker daemon (docker socket). This image has no docker CLI on purpose; use a remote sandbox provider.

## Rules

| Rule | Why |
|---|---|
| GitHub-hosted runners only — never self-hosted | public repo: its workflows must never run on Riventic infrastructure |
| No repository secrets; push with `GITHUB_TOKEN` (`packages: write`) | nothing to leak |
| No `pull_request_target` | fork PRs must never get write access |
| Third-party actions pinned to a full commit SHA | tags are mutable |
| Every image is built from one resolved commit; its sha is in the `revision` label and, for a branch, in the image tag | reproducible: a branch moves, a commit does not |
| Deploy a branch build only from a reviewed commit (`main@<sha>`) | upstream publishes `main` in bulk pushes, without a release |
| Consumers pin images by digest | a tag can be re-pushed |

## License

AGPL-3.0, same as upstream Macro.
