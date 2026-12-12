# Office Rendering, Job Control, and Completion Design

## Intent

Add three connected capabilities to Universal Print while preserving its local-first privacy model:

1. High-fidelity DOCX printing, including fonts, images, tables, layout, and Bengali text.
2. Cancel, pause, resume, retry, and print-again actions where the destination supports them.
3. Honest end-to-end job state reporting that distinguishes submission, queue progress, printer-reported completion, and unknown physical output.

The purpose is to make Windows-connected and standards-capable IPP printing dependable enough for ordinary use without claiming more certainty than the printer or operating system can provide.

## Goals

- Preserve DOCX layout by using an Office-compatible renderer rather than the existing plain-text extraction path.
- Keep document content on the phone and the user's paired Windows PC; add no cloud service.
- Support job control for Windows spooler jobs and IPP jobs when the printer advertises the required operations.
- Let users retry or print again from mobile history when the retained private job artifact is still available.
- Report precise, source-attributed states such as `Accepted by spooler`, `Printing`, and `Printer reported completed`.
- Add only focused tests covering conversion routing, job-control APIs, history actions, and state transitions.

## Non-goals

- No cloud conversion or remote account system.
- No promise that paper physically exited the printer unless future hardware provides a specific physical-output signal.
- No attempt to control a job after it has been handed to Android's system print service; Android owns that job.
- No full Office editor or document-layout engine in Flutter.
- No full regression run as part of this feature unless a focused failure indicates wider impact.

## Anti-goals

- Do not label a merely submitted or vanished queue item as physically printed.
- Do not silently fall back to lossy DOCX text extraction when the user selected accurate rendering.
- Do not keep unlimited copies of private documents on the phone or Windows PC.
- Do not expose pause/resume/cancel buttons when the destination cannot perform the operation.

## Constraints

- Microsoft does not support unattended Office automation from a Windows service. Word rendering must run through the interactive Windows Host process in the signed-in user's session, isolated behind a renderer interface and a bounded timeout.
- LibreOffice headless is an optional local fallback when configured or installed; it is not silently downloaded.
- Direct IPP printers generally do not accept DOCX. DOCX must be rendered to PDF before IPP submission.
- Android system printing exposes submission to the platform but not ongoing job control or reliable completion callbacks to this app.
- Windows spooler and IPP `completed` states are printer/queue reports, not proof from a physical paper sensor.

## Approaches Considered

### 1. Local-first Windows-assisted rendering — selected

The paired Windows system renders DOCX locally. Microsoft Word is preferred when the interactive Host is running and Word is installed. LibreOffice headless is the optional fallback. The resulting PDF is returned for preview and then submitted through the existing print pipeline.

Tradeoffs: best fit for the existing privacy model and Windows connector, but accurate DOCX rendering requires a paired PC with a usable renderer. Android-only users need an installed Office application for the external-print fallback.

### 2. Cloud conversion

A backend converts DOCX to PDF and could centralize job tracking.

Rejected because it introduces document upload, accounts, hosting cost, connectivity requirements, and a substantially different privacy model.

### 3. Commercial mobile Office SDK

An embedded Android SDK renders DOCX directly on the phone.

Rejected for now because of licensing cost, application size, vendor lock-in, and integration risk.

## User Experience

### DOCX selection and preview

- When a DOCX is selected and a paired Windows host is available, the print-options sheet shows `Accurate Office rendering via <PC name>`.
- Preview requests a rendered PDF from that host. The app shows conversion progress and a clear error when neither Word nor LibreOffice is available.
- For a Windows destination, the rendered PDF flows through the existing options and connector print path.
- For an IPP destination, the app first renders via the chosen paired Windows host, then sends the PDF to the IPP printer.
- Without a paired renderer, the app offers `Open in an Office app` through Android instead of silently producing a text-only PDF. The existing text-only conversion remains available only as an explicitly labeled fallback.

### Job history actions

Each history item can expose actions based on its destination and state:

- `Cancel`: queued, paused, spooling, or printing jobs when supported.
- `Pause` / `Resume`: active Windows jobs and IPP jobs that advertise hold/release operations.
- `Retry`: resubmit failed or canceled jobs using the retained private artifact.
- `Print again`: submit a completed or previously submitted job with its saved options.
- `Choose file again`: shown when the retained artifact has expired or was removed.

Destructive controls require confirmation. The card updates immediately to `Cancel requested`, `Pause requested`, or `Resume requested`, then reconciles with the next authoritative status response.

### Status language

The shared status model uses these broad phases:

- `Preparing`: rendering or transforming the document.
- `Submitted`: request accepted but no queue identifier confirmed.
- `Queued` / `Spooling` / `Paused` / `Printing`: reported by the queue or printer.
- `Printer reported completed`: Windows spooler or IPP reports terminal success.
- `Canceled` / `Failed`: terminal negative outcome.
- `Status unavailable`: the app lost authoritative visibility.
- `Handed to Android`: Android system print service owns the job.

The UI includes a short source label such as `Windows spooler`, `IPP printer`, or `Android system`. It never displays `Physically printed`.

## Mobile Data Model

Extend `PrintRecord` with backward-compatible optional fields:

- destination kind and stable printer/host identifiers;
- remote job ID and, for IPP, job URI when supplied;
- normalized job state and state source;
- serialized `PrintJobOptions`;
- retained-artifact key, original filename, MIME type, and expiry;
- last status check and status detail/reason.

Legacy records continue to render and simply lack job actions.

Retained artifacts live in Android app-private storage, not shared storage. Use a seven-day TTL, a maximum of 20 artifacts, and a 200 MB total cap, evicting oldest artifacts first. Clearing history also removes the related artifacts. Secure-storage tokens remain separate from document artifacts.

Retain the final PDF bytes actually submitted to the destination. Retry and print-again resend that stable output instead of depending on the original DOCX or renderer still being available. A retry or print-again action creates a new history record with its own remote job identity and a `parentRecordId` pointing to the earlier attempt; the original record is never mutated into a new attempt.

## DOCX Rendering Architecture

Introduce a renderer abstraction on Windows:

- `IOfficeRenderer` reports availability and renders a DOCX input to a PDF output.
- `WordOfficeRenderer` is hosted by the interactive Windows Host process and uses Word export-to-PDF with alerts, macros, links, and document mutation disabled as far as the automation API permits.
- `LibreOfficeRenderer` runs a configured local `soffice` executable headlessly in an isolated temporary directory with a strict timeout.
- The Agent brokers render requests to the Host renderer over authenticated local IPC. If Word is unavailable, it tries the configured LibreOffice renderer. Every input/output temp file is private, size-limited, uniquely named, and deleted in `finally` cleanup.

Add authenticated connector endpoints:

- `GET /renderers` returns available local renderers and supported formats.
- `POST /render` accepts DOCX up to the existing upload limit and returns a PDF with renderer metadata.

The mobile `DocumentService` keeps its current PDF/image/text transformations, but routes accurate DOCX conversion through a `DocumentRenderService`. It caches a rendered PDF only for the active preview/job and the bounded history artifact policy.

Word rendering runs in a dedicated helper process and creates a separate automation instance. It must never attach to, close, kill, or mutate an existing user Word session or open user document. On timeout the Host terminates only the helper it created; the helper attempts to quit only the Word instance it created. If this isolation cannot be established, Word is reported unavailable and the pipeline tries LibreOffice.

## Windows Job Control

Extend `IPrintService` and WinSpool interop with operations based on `SetJob`:

- cancel/delete;
- pause;
- resume;
- status lookup returning raw flags, pages printed, total pages, and terminal classification.

Add paired-device endpoints:

- `POST /jobs/{jobId}/cancel?printer=...`
- `POST /jobs/{jobId}/pause?printer=...`
- `POST /jobs/{jobId}/resume?printer=...`

Every operation validates the bearer token, exact printer identity, positive job ID, and that the job currently belongs to the named queue. Responses return the resulting normalized state rather than unconditional success.

The Agent records the authenticated submitting device ID with each Windows job. Job-control endpoints authorize only the device that submitted that job (with a separate local-admin path reserved for the Windows Host UI); a paired phone cannot control another device's or a desktop user's queue entries.

History file updates move behind one singleton repository with an async lock and atomic temp-file replacement so concurrent submissions, controls, and status updates cannot lose records.

## IPP Job Control

Extend `IppService` with:

- `Get-Job-Attributes` for `job-state`, `job-state-reasons`, pages, and identifiers;
- `Cancel-Job`;
- `Hold-Job` and `Release-Job` when advertised;
- decoding for integer and enum IPP attribute tags.

Capture both `job-id` and `job-uri` from Print-Job responses. Prefer `job-uri` for later operations. Capability probing requests `operations-supported`; the UI only exposes supported actions. Unsupported operations produce a clear message without changing the local state to success.

## Completion Tracking

### Windows

Poll the authoritative queue while the app is active and after a job action. Interpret explicit `PRINTED` or `COMPLETE` flags as `Printer reported completed`. If a job disappears without a previously observed completion flag, report `Left queue; completion unconfirmed`, not success. Printer faults and deletion states remain visible.

The Windows Agent, not the phone, owns authoritative Windows-job observation so tracking continues while the mobile app is backgrounded or closed. It persists observed transitions and tracks nonterminal jobs for up to 24 hours. The mobile app fetches the current persisted state when opened or manually refreshed.

### IPP

Poll `Get-Job-Attributes` until the job reaches completed, canceled, or aborted, or until the tracking window expires. Preserve `job-state-reasons` in history. A missing job after prior acceptance becomes `Status unavailable`, unless the printer previously reported `completed`.

Direct IPP tracking remains phone-owned because no always-on local service exists for those printers. Poll while the app is active for up to 15 minutes, resume on app foreground/manual refresh when a job URI or ID remains available, and otherwise leave the honest `Status unavailable` or last authoritative state. A submitted job that never receives an identifier becomes `Submitted; tracking unavailable` after the initial request completes.

### Android system printing

Record only `Handed to Android` or `Canceled before handoff`. No pause/resume/cancel controls appear in this app.

## Error Handling and Security

- Reject malformed DOCX archives, macro-enabled formats, unsupported MIME types, oversized payloads, and invalid PDF renderer output.
- Rendering timeouts terminate the isolated renderer process and clean its temporary workspace.
- Use existing pinned TLS and paired-device tokens for render and job-control requests.
- Do not include document content, filenames beyond necessary job labels, or bearer tokens in diagnostic logs.
- Surface renderer/storage failures to the user instead of silently falling back.

## Focused Verification

Only related tests are required:

- Flutter model serialization and legacy migration for extended `PrintRecord`.
- DOCX routing: Windows renderer, external Office fallback, explicit text-only fallback, and errors.
- Windows connector client tests for renderer discovery/render and cancel/pause/resume responses.
- IPP codec tests for job state, operations supported, cancel, hold, release, and enum decoding.
- History UI tests for state-specific controls, confirmations, retry, print again, and expired artifacts.
- .NET renderer selection/fallback/timeout/cleanup tests using fakes rather than installed Word.
- .NET WinSpool command mapping and endpoint authorization/validation tests.
- Completion-state transition tests, especially disappearance without confirmed completion.

No unrelated full Flutter test suite is required for this work. Run the analyzer/build only when a touched integration boundary needs it.

## Builder Decisions

The implementer may choose internal class names, IPC message structure, artifact repository layout, polling intervals within reasonable battery/network limits, and exact copy for transient errors, provided the behavior and honesty rules above remain intact.
