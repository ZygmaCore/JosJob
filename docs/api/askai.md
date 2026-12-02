# AskAI API and operations

The assistant's user-facing name is **JosJob** (D25).

AskAI answers learning and career questions from authorized JosJob evidence, with labelled general AI guidance when career sources are unavailable or insufficient. The Flutter entry point is `/askai`, also available from the dashboard, Jobs, CV and course-material views. [The implementation plan](../plans/2026-12-01-askai-rag.md) records the initial scope and deferred work; D24 extends career fallback behavior.

## Enable AskAI

Apply database migrations with the normal release migration procedure. AskAI uses the existing pgvector extension and adds `askai_sources`, `askai_source_versions`, `askai_chunks` and `askai_request_limits`. The migration also installs a document-update trigger that immediately invalidates indexed material.

Set these server environment variables and restart the backend:

| Variable | Meaning |
| --- | --- |
| `ASKAI_ENABLED=true` | Enables questions, background indexing and reconciliation. Defaults to false. |
| `ASKAI_PROVIDER` | `auto` (default Gemini then 9Router), or `nvidia` for an explicit NVIDIA-only test. |
| `NVIDIA_API_KEY` | Server-only NVIDIA API credentials when selecting `nvidia`. |
| `NVIDIA_CHAT_MODEL` | NVIDIA chat model, default `nvidia/nemotron-3.5-lightning-30b-a3b`. |
| `ASKAI_EMBEDDING_PROVIDER` | `gemini` (default) or `lexical` to avoid Gemini embedding calls during local NVIDIA tests. |
| `GEMINI_API_KEY` | Gemini credentials for chat and learning embeddings. Never sent to Flutter. |
| `ASKAI_CHAT_MODEL` | Chat model, default `gemini-3.5-flash-lite`. Separate from CV/embedding model settings. |
| `ASKAI_EMBEDDING_MODEL` | Retrieval model, default `gemini-embedding-2`, with 1536 output dimensions. |
| `ASKAI_ROUTER_URL` | Optional backend-only OpenAI-compatible base URL, including `/v1`. |
| `ASKAI_ROUTER_MODEL` | Required when enabling 9Router generation fallback. |
| `ASKAI_ROUTER_KEY` | Optional router authentication token. |

Keep 9Router in the existing backend-only deployment topology; do not publish its port or give its URL/key to the client. Generation uses Gemini first, then the configured router, and returns the actual model provenance. With no Gemini embedding key, learning uses explicit lexical indexing/search. Query-embedding failures also use lexical search; incompatible vectors are never compared. A configured embedding provider that fails during ingestion leaves that source failed for retry rather than publishing a partial version.

The chat default follows Google's [current replacement guidance](https://aistudio.google.com/docs/deprecations#gemini-2.5-flash-models) for new integrations. Pin an available model explicitly for the deployment and verify its API support and quota during the synthetic smoke check.

Learning files must be canonical HTTPS objects under the configured `JosjobMs.Storage` public base URL/bucket prefix. Files on arbitrary hosts, redirects, paths outside the prefix and URLs with credentials/query strings are rejected. Configure the existing S3/R2 storage integration before uploading material.

## Local NVIDIA testing

Keep credentials in ignored `envs/.dev.overrides.env`, with `ASKAI_ENABLED=true`,
`ASKAI_PROVIDER=nvidia`, `NVIDIA_API_KEY`, `NVIDIA_CHAT_MODEL` and
`ASKAI_EMBEDDING_PROVIDER=lexical`. Selecting NVIDIA bypasses Gemini and 9Router
generation; the model runs at NVIDIA while the JosJob application runs locally.
The adapter uses NVIDIA's [hosted chat API](https://build.nvidia.com/nvidia/nemotron-3.5-lightning-30b-a3b),
constrained JSON output and disabled reasoning for short interactive answers.

For the prepared local Docker image, `envs/askai-local.compose.yml` overrides
`josjob_be.image` to `josjob-be:askai-nvidia-local` and adds
`envs/.dev.overrides.env` to that service's `env_file` list. Both override files
are ignored by Git. With Docker Desktop running, start this configuration with:

```powershell
.\scripts\start-askai-local.ps1
```

The script starts the existing local services and copies the current Flutter
release bundle into the frontend container when available. Open
`http://localhost:8081/askai?mode=career`. Existing fictional CV demo candidates
are documented in [the local demo guide](../cv-relevance-demo.md).
Career questions work without storage credentials. Learning uploads still need
the configured S3/R2 integration; local NVIDIA selection does not bypass source
authorization or canonical storage URL validation.

The prepared stack was checked with an authenticated career question against a
fictional CV demo job. It returned an `answered` response from
`nvidia/nemotron-3.5-lightning-30b-a3b` with a validated citation. A separate
synthetic lesson check also passed generation and citation validation; real
learning-file ingestion still needs the storage configuration above.
The Chrome browser check passed sign-in from the direct AskAI link, page
refresh, question submission and rendering an NVIDIA answer with its source
card. Flutter uses the path URL strategy and retains AskAI context through
sign-in.
The floating-chat Chrome check also passed guest launcher → sign-in → Enter
submission to NVIDIA, source rendering, close/reopen and desktop-to-mobile
resize with the answer preserved and no uncaught browser errors. The full
Flutter suite passes 143 tests, including draft/message retention on resize and
general-guidance labels with separate related-source cards.
The natural-chat check answered an Elixir question without a role filter, asked
which role an ambiguous salary question referred to, and used the role reply to
answer that original question with citations. General questions do not require
a target role when the available evidence can answer them directly.
The D24 live NVIDIA API check answered an unlisted `marine biologist` clarification
with labelled general guidance and no citations, matched `MLOps` to related role
families with separately authorized listing cards, and retained sourced answers
for `backend`. Backend `mix precommit` passes, including 256 web tests.
Chrome also verified a real NVIDIA answer to the unlisted-role clarification
and rendered its general-guidance label without citation cards.

## Add learning material

In the teacher workspace, upload a text PDF, TXT or Markdown file and select a course the teacher instructs. Leaving the selection at **Personal library** keeps the document outside AskAI. Videos remain standalone and are not indexed. DOC/DOCX uploads remain supported by the document library but are outside this AskAI extractor slice.

`POST /api/documents` now accepts an optional `course_id`. The server derives its organization from an authorized instructor/management class; a learner cannot attach an arbitrary document to a course by supplying IDs. Existing uploads without `course_id` keep their previous behavior. Admins can also use the existing course-material linking flow.

The reconciler discovers up to 100 new/changed course documents per minute. An authorized first question also ensures indexing intent exists. Oban performs extraction, Unicode passage splitting and optional embedding. Unchanged ready documents skip extraction. Replacing any document metadata invalidates its active version immediately; successful indexing publishes a complete current version. Deleting a document/account cascades indexed text. Reconciliation also removes indexes for detached/orphaned course documents.

## Natural questions and role clarification

Career answers use `answer_basis = sources` or `general_knowledge`. Direct source
matches keep citation checks. A missing role match triggers a bounded intent
pass (six-second receive timeout, at most six aliases and three known family
tags), then a search for related public roles under the same explicit filters.
Unrecognized roles are not forced into an unrelated family. Planning failure
still allows the normal general-advice request; actual provider outages remain
provider errors. Ordinary job discovery makes no additional AI calls.

With no matching evidence, related-only evidence, or an insufficient sourced
answer, Career can request general model knowledge without forwarding retrieved
job/CV text. This returns `status = answered`, `answer_basis = general_knowledge`
and empty `citations`. The UI labels it **General AI guidance**. Authorized
`related_sources`, if any, appear separately as **RELATED IN JOSJOB**. They are
not citations proving requirements for the requested role. If opted-in CV facts
were excluded from general generation, `cv_context` is `not_used`.

`retrieval_match` is `direct`, `overview`, `related` or `none`. Role aliases/tags
are internal search hints, never client-provided ownership or access overrides.
The server rechecks related records using the same plan before returning them.
Factual claims about current JosJob vacancies, employers and salaries still
require sources; general guidance must not invent those facts or source URLs.
Learning has no general-knowledge fallback and preserves material authorization.
All planning/generation attempts share the existing 30-second request deadline.

Short replies such as `backend` resolve the pending question as a broad role
family; they do not require an exact job title. Generation receives the combined
original request and reply, the latest message, and recognized role families.
Opening no particular job listing does not mean that the role is still unknown.
If a provider asks for the supplied role again, AskAI makes one bounded recovery
attempt under the existing request deadline. A persistent repeat returns the
`answer_unavailable` error with safe source links instead of another copy of the question.
Other genuinely missing details and explicitly rejected roles remain eligible
for clarification.

The chat has no separate role input. AskAI uses a role or skill named in the
message, and answers broad questions when available evidence is sufficient.
When a target role is essential but missing, the model asks for it in the chat
instead of assuming one of the retrieved jobs is the user’s target.

Without a selected job or explicit API search filter, career retrieval searches
public active job titles, requirements and descriptions using the question. It
ranks up to 40 matches before selecting five, preserves location/work-mode and
other explicit filters, and retains D23 ordering for opted-in CV comparisons.
No AI or embedding calls are added to regular job discovery.

A `needs_clarification` response contains a short question and no citations or
links. The next reply carries only the pending user clarification context,
bounded to 4,000 characters. It clears after a substantive answer, new chat or
context/account change. Other earlier messages remain display-only; they are
not sent as general conversation history. Sourced factual answers still require
validated citations. Learning questions without evidence retain the empty state;
Career may use the labelled general-guidance path above.

## Ask a question

The Flutter app has a bottom-right AskAI launcher that opens an animated chat
panel on the left. The underlying page stays in place. On phones the panel
fills the screen and keeps its message composer above the keyboard. Messages
use chat bubbles with clickable source links; learning/career selection stays
visible and course/CV options are behind **Chat context**. Enter sends a
message and Shift+Enter inserts a line break.

Close, Escape and clicking outside dismiss the panel. Reopening the launcher
preserves this in-memory conversation; **New chat**, account changes and
context changes clear it. Course/job AskAI actions open this same panel with
their selected context. Existing `/askai` links open the panel over the user's
home after sign-in. The launcher artwork is isolated in `AskaiLauncher` for a
future mascot. Signed-out visitors get a sign-in invitation before chatting.

All endpoints below require a Bearer access token. `POST /api/askai/questions` accepts:

```json
{
  "request_id": "a98bca91-5089-46a0-8916-b6e414c9ef56",
  "question": "Explain transactions from this course.",
  "context": {"mode": "learning", "course_id": "course-uuid", "class_id": "optional-class-uuid"}
}
```

Learning requires a currently visible active course and enrollment/instruction/management admission. An optional class must belong to that course and be admitted. Admission preserves the catalog's existing enrollment-existence semantics. AskAI indexes only explicit course documents; it excludes unrelated personal documents that legacy class responses may also list.

Career context has this shape:

```json
{
  "mode": "career",
  "job_id": "optional-job-uuid",
  "include_my_cv": false,
  "filters": {"q": "Elixir", "location": "Bandung", "work_mode": "hybrid"}
}
```

Allowed filters are `q`, `location`, `industry`, `employment_type` and `work_mode`. Every value must be a string of at most 240 bytes. A selected job must be public and active, including for its owner. Without a selected job, retrieval uses bounded public listing results and D23 ordering when owned CV context is selected. It performs no embedding calls.

`include_my_cv` defaults to false. Opt-in sends only the authenticated user's saved reviewed skills to the model, with the existing deterministic job-specific skill comparison. It sends no PDF, contact fields or another user's profile. Missing skills remain advisory. Accessible catalog descriptions may support course recommendations; these do not grant access to course materials. Hiring/application snapshots and coaching conversations are excluded.

Questions contain 1–2,000 characters. Optional top-level `clarification_for` contains 1–4,000 characters of pending user clarification context; it grants no source access. Context accepts only the documented fields; user/org/source owner overrides are rejected. There is one active request per user and a database-backed limit of ten questions per minute. Reusing an active request ID cannot start a second generation; reusing it with a different payload returns a conflict. Completed answers are not cached or resumable. The server deadline is 30 seconds and the client waits up to 35 seconds.

Success returns `data` with `request_id`, `mode`, `status`, `answer`, `citations`, `answer_basis`, `retrieval_match`, `related_sources`, `retrieval_method`, `cv_context`, `provider` and `model`. Status is `answered`, `needs_clarification` or `insufficient_context`; CV context is `off`, `included`, `missing` or `not_used`. Citation IDs such as `S1` are generated from retrieved records and checked against inline references before a sourced answer is accepted. General answers have no citations.

Each citation includes `id`, `kind`, `source_id`, `title`, `excerpt`, `route` and a revision hash. Learning citations also include version metadata. Page numbers are omitted because the extractor does not yet preserve verified page locations. Flutter renders generated answer text without activating model-supplied links.

| HTTP status | Error codes |
| --- | --- |
| 401 | `unauthorized` |
| 404 | `not_found`, including inaccessible contexts |
| 409 | `indexing`, `stale_context`, `request_in_progress`, `idempotency_conflict` |
| 422 | `invalid_params`, `unsupported_materials` |
| 429 | `rate_limited` |
| 503 | `disabled`, `index_failed`, `provider_unavailable`, `answer_unavailable`, `unavailable` |

`provider_unavailable` and `answer_unavailable` can also return `sources`: safe source cards reauthorized after the failed generation. Flutter preserves the question for retry. `answer_unavailable` distinguishes repeated role clarification from an unreachable provider. Access or evidence changes during generation discard the answer. Citation membership checks establish source identity; they do not prove that every generated claim is entailed by its source.

## Open or reindex a document source

`GET /api/askai/sources/:id?course_id=...&class_id=...` repeats current learning admission and canonical association checks before returning `data: {title, url}`. Flutter uses its authenticated API client for this step, then opens the approved storage URL. Storage URLs use the application's existing public-object behavior; API admission does not revoke copies already downloaded or separately shared outside the app.

`POST /api/askai/sources/:id/reindex` requires document ownership, course management permission or instruction of that document's course. It returns HTTP 202 with `data.status = "queued"`. Reindex only after correcting an unreadable file/provider configuration. No extracted text or provider error body is exposed.

## Verification and rollout

`mix precommit` passes in the isolated WSL test workspace. The suite includes ingestion idempotency, stale worker rejection, document deletion/invalidation, material admission/revocation, CV opt-in, draft job rejection, request leases/rate limits, canonical storage URL checks, retrieval embedding formats and generation fallback/citation handling. `POSTGRES_SOCKET_DIR` is an optional test-only setting for Unix socket connections when localhost forwarding is unavailable.

The labelled [60-question corpus](../../apps/josjob_web/test/fixtures/askai_evaluation.json) exercises English/Indonesian learning retrieval, career evidence and skill gaps, insufficient evidence and unauthorized contexts. It runs against deterministic provider fixtures; it is a retrieval/access evaluation, not certification of a live model's factual accuracy. The fixture test requires expected learning evidence in at least 18 of 20 contexts and checks all career/negative cases.

Focused Flutter analysis and tests cover context selection, opt-in defaults, error recovery, authenticated source opening, discarding late answers and mobile/desktop layout. Optional `ASKAI_SCREENSHOTS=true` during the AskAI widget tests writes previews to `outputs/askai` using bundled fonts.

Before enabling for a cohort, run a manual check with the chosen Gemini and router models using synthetic evidence, verify real stored PDF extraction and inspect answer claims against citations. The semantic cutoff of 0.55 is an initial tuning value; validate it with the deployed corpus. Live provider quality and actual storage/network behavior require this deployment check.

Telemetry event `[:josjob, :askai, :question]` records duration/citation count and safe request ID, mode, provider/model, retrieval method and success/error metadata. Questions, CV facts and passage text are not logged or saved as chat history. Rate-limit rows retain only the latest request ID/payload hash and counters per user. The Flutter transcript is memory-only, capped at 20 turns and cleared on context/account changes.

Rollback sets `ASKAI_ENABLED=false` and restarts the backend. Pending indexing/reconciliation workers check the flag before work. Keep additive tables for diagnosis; existing CV, ranking, applications and chat endpoints continue independently. Streaming, general conversational follow-ups, saved history, OCR, transcripts and automated actions remain deferred.
