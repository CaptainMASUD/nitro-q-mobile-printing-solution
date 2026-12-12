# Office Rendering and Print Job Control Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add local high-fidelity DOCX rendering, destination-aware job controls, retry/print-again, and honest printer-reported completion states across the Flutter app, Windows Agent, and direct IPP path.

**Architecture:** The Flutter app stores a normalized job record plus a bounded private copy of the final submitted PDF. Accurate DOCX preview/rendering is delegated over pinned HTTPS to a paired Windows Agent; the Agent uses an interactive Host named-pipe renderer for isolated Word export and a local LibreOffice fallback. Windows Agent and direct IPP paths expose explicit job-state/control APIs, while Android system printing remains handoff-only.

**Tech Stack:** Flutter/Dart, Android app-private filesystem, Dart `HttpClient`, IPP/1.1, ASP.NET Core .NET 10, WPF Host, Windows named pipes, WinSpool `SetJob`, late-bound Word COM, optional LibreOffice CLI, xUnit, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-12-office-rendering-job-control-design.md`

## Global Constraints

- Keep documents local to the phone and paired Windows PC; add no backend or cloud dependency.
- Never display `Physically printed`; the strongest success label is `Printer reported completed` with its source.
- Job controls may affect only jobs submitted by the authenticated device, except the existing local-admin Host path.
- Word automation must never attach to, close, kill, or mutate an existing Word session or open user document.
- Retain only the final submitted PDF: seven-day TTL, maximum 20 artifacts, maximum 200 MB, oldest-first eviction.
- A retry/print-again creates a new record with `parentRecordId`; it never rewrites the earlier attempt.
- Direct IPP tracking is phone-owned; Windows tracking is Agent-owned for up to 24 hours.
- Android system printing remains `Handed to Android` with no in-app cancel/pause/resume.
- Use TDD for each behavior and run only the focused test files named below, plus a targeted analyzer on changed Dart files and targeted .NET build/tests at the final boundary.

## Review Focus

- A malicious paired device guessing another queue job ID must receive 403/404 and must not control the job; covered in Task 4 endpoint tests.
- A malformed/ZIP-bomb-like DOCX, macro-enabled Office file, oversized upload, or non-PDF renderer output must fail before printing and clean temporary files; covered in Tasks 6 and 7.
- A Word timeout while the user has documents open must terminate only the dedicated helper and leave the user's Word session untouched; covered by process-boundary tests in Task 6.
- An IPP printer returning enum/integer attributes, unsupported operations, or a disappearing job must produce a stable honest state without exposing invalid controls; covered in Task 5.
- Artifact eviction during retry or app restart must degrade to `Choose file again` without deleting another record's shared artifact prematurely; covered in Tasks 1 and 9.

---

### Task 1: Normalized Mobile Job Records and Private Artifact Store

**Files:**
- Modify: `pubspec.yaml`
- Modify: `lib/models/print_record.dart`
- Modify: `lib/models/print_job_options.dart`
- Create: `lib/services/print_artifact_store.dart`
- Modify: `lib/services/app_storage.dart`
- Modify: `lib/services/app_controller.dart`
- Test: `test/print_record_and_artifact_store_test.dart`

**Interfaces:**
- Produces: `enum PrintDestinationKind { android, ipp, windows }`
- Produces: `enum PrintJobState { preparing, submitted, queued, spooling, paused, printing, completed, canceled, failed, unavailable, handedToAndroid }`
- Produces: backward-compatible optional `PrintRecord` fields `destinationKind`, `printerId`, `hostId`, `remoteJobId`, `remoteJobUri`, `stateSource`, `options`, `artifactKey`, `artifactExpiresAt`, `parentRecordId`, and `lastChecked`.
- Produces: `PrintJobOptions.toJson()` and `PrintJobOptions.fromJson(Map<String, dynamic>)`.
- Produces: `PrintArtifactStore({Directory? root, DateTime Function()? clock, int maxArtifacts = 20, int maxBytes = 200 * 1024 * 1024, Duration ttl = const Duration(days: 7)})` with `put`, `read`, `exists`, `delete`, `prune`, and `clear`.
- Produces: `AppController.createRetryRecord(PrintRecord source, {required String newId, required DateTime now})` and artifact cleanup from `clearHistory`.

- [ ] **Step 1: Write failing model and artifact tests**

Add tests proving legacy JSON still decodes, new state/options fields round-trip, retries get a new ID and `parentRecordId`, expired artifacts return null, oldest-first eviction respects both 20-file and 200 MB limits, and clearing one record does not delete a referenced artifact until no record references it.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `flutter test --no-pub test/print_record_and_artifact_store_test.dart`

Expected: FAIL because the new enums, fields, JSON methods, and store do not exist.

- [ ] **Step 3: Implement the normalized record and option serialization**

Keep existing required constructor parameters and map legacy string statuses to `PrintJobState` only when the new `jobState` key is absent. Serialize enum names and ISO-8601 timestamps; invalid optional values fall back to null/`unavailable` without discarding the entire history list.

- [ ] **Step 4: Implement `PrintArtifactStore` and controller lifecycle**

Add `path_provider` and write PDFs atomically under its application-support directory using generated opaque keys, validate `%PDF-`, prune on startup and after each write, and reference-count keys from current history before deletion.

- [ ] **Step 5: Run the focused test and verify pass**

Run: `flutter test --no-pub test/print_record_and_artifact_store_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add pubspec.yaml pubspec.lock lib/models/print_record.dart lib/models/print_job_options.dart lib/services/print_artifact_store.dart lib/services/app_storage.dart lib/services/app_controller.dart test/print_record_and_artifact_store_test.dart
git commit -m "feat(history): persist controllable print jobs and artifacts"
```

### Task 2: Atomic Windows Job Repository and Device Ownership

**Files:**
- Modify: `windows_agent/src/UniversalPrint.Shared/Models/PrintJobRecord.cs`
- Create: `windows_agent/src/UniversalPrint.Agent/Jobs/IPrintJobRepository.cs`
- Create: `windows_agent/src/UniversalPrint.Agent/Jobs/JsonPrintJobRepository.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Program.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Ipc/NamedPipeIpcServer.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/UniversalPrint.Agent.csproj`
- Test: `windows_agent/tests/UniversalPrint.Agent.Tests/PrintJobRepositoryTests.cs`

**Interfaces:**
- Consumes: authenticated `PairedDevice.DeviceId` from the existing token vault.
- Produces: `PrintJobRecord.DeviceId`, `NormalizedState`, `StateSource`, `LastCheckedAt`, `CompletedAt`, and `StatusDetail`.
- Produces: `IPrintJobRepository.GetAllAsync`, `FindAsync(int jobId, string printer, CancellationToken)`, `UpsertAsync(PrintJobRecord, CancellationToken)`, `UpdateStateAsync`, and `ClearAsync`.

- [ ] **Step 1: Write failing repository tests**

Test concurrent `UpsertAsync` calls retain every record, replacement is atomic (no partial JSON), lookup matches job ID plus exact printer, device ownership persists, and legacy history JSON migrates with safe defaults.

- [ ] **Step 2: Run the focused .NET tests and verify failure**

Run: `dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~PrintJobRepositoryTests`

Expected: FAIL because the repository types do not exist.

- [ ] **Step 3: Implement the singleton repository**

Use one `SemaphoreSlim`, read under the same lock used for write, write to a unique sibling temp file, flush, and `File.Move(temp, target, true)`. Cap at 200 newest records.

- [ ] **Step 4: Register and route all Agent/IPC history access through the repository**

Replace direct `history.json` reads/writes/deletes in `Program.cs` and `NamedPipeIpcServer.cs`. Record the authenticated submitting device ID and use `Submitted`/`AcceptedBySpooler` rather than unconditional `Completed` on initial submission.

- [ ] **Step 5: Run the focused tests and verify pass**

Run: `dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~PrintJobRepositoryTests`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add windows_agent/src/UniversalPrint.Shared/Models/PrintJobRecord.cs windows_agent/src/UniversalPrint.Agent/Jobs windows_agent/src/UniversalPrint.Agent/Program.cs windows_agent/src/UniversalPrint.Agent/Ipc/NamedPipeIpcServer.cs windows_agent/src/UniversalPrint.Agent/UniversalPrint.Agent.csproj windows_agent/tests/UniversalPrint.Agent.Tests/PrintJobRepositoryTests.cs
git commit -m "fix(agent): make print history atomic and device-owned"
```

### Task 3: Windows Spooler Controls and Agent-Owned Completion Tracking

**Files:**
- Modify: `windows_agent/src/UniversalPrint.Shared/Native/WinSpool.cs`
- Modify: `windows_agent/src/UniversalPrint.Shared/Models/ApiResponses.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Spooler/IPrintService.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Spooler/WindowsPrintService.cs`
- Create: `windows_agent/src/UniversalPrint.Agent/Jobs/PrintJobTracker.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Program.cs`
- Test: `windows_agent/tests/UniversalPrint.Agent.Tests/JobControlTests.cs`

**Interfaces:**
- Consumes: `IPrintJobRepository` from Task 2.
- Produces: `enum PrintJobCommand { cancel, pause, resume }` and `IPrintService.ControlJobAsync(string printerName, int jobId, PrintJobCommand command, CancellationToken)`.
- Produces: `JobControlResponse { Success, JobId, Printer, State, Message }`.
- Produces: hosted `PrintJobTracker` polling known nonterminal Windows jobs for at most 24 hours.

- [ ] **Step 1: Write failing WinSpool command/state tests**

Test `SetJob` maps cancel to `JOB_CONTROL_DELETE`, pause to `JOB_CONTROL_PAUSE`, resume to `JOB_CONTROL_RESUME`; invalid IDs/printers fail; explicit `PRINTED`/`COMPLETE` becomes `completed`; disappearing without a previously observed completion becomes `unavailable` with `Left queue; completion unconfirmed`.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~JobControlTests`

Expected: FAIL because control and tracker interfaces do not exist.

- [ ] **Step 3: Add native constants/PInvoke and implement `ControlJobAsync`**

Add `SetJob` and the three control constants to `WinSpool`. Reopen the exact named printer, confirm the job exists in that queue, issue one command, and return the immediately re-read normalized state.

- [ ] **Step 4: Implement and register `PrintJobTracker`**

Track repository records whose source is Windows and state is nonterminal. Persist every observed transition; never convert disappearance to completion; back off polling after the first minute and stop after 24 hours or terminal state.

- [ ] **Step 5: Run the focused test and verify pass**

Run: `dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~JobControlTests`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add windows_agent/src/UniversalPrint.Shared/Native/WinSpool.cs windows_agent/src/UniversalPrint.Shared/Models/ApiResponses.cs windows_agent/src/UniversalPrint.Agent/Spooler windows_agent/src/UniversalPrint.Agent/Jobs/PrintJobTracker.cs windows_agent/src/UniversalPrint.Agent/Program.cs windows_agent/tests/UniversalPrint.Agent.Tests/JobControlTests.cs
git commit -m "feat(agent): control and track Windows spooler jobs"
```

### Task 4: Authorized Windows Job-Control HTTP API and Flutter Client

**Files:**
- Modify: `windows_agent/src/UniversalPrint.Agent/Program.cs`
- Modify: `lib/services/windows_connector_service.dart`
- Modify: `lib/services/smb_service.dart`
- Test: `windows_agent/tests/UniversalPrint.Agent.Tests/JobControlEndpointTests.cs`
- Test: `test/windows_job_control_client_test.dart`

**Interfaces:**
- Consumes: `IPrintService.ControlJobAsync` and `IPrintJobRepository.FindAsync` from Tasks 2–3.
- Produces: authenticated `POST /jobs/{jobId:int}/cancel|pause|resume?printer=...`.
- Produces: `WindowsConnectorService.controlJob(PrinterDevice printer, int jobId, WindowsJobCommand command)` and `getJobStatus` returning the normalized server state/source/detail.

- [ ] **Step 1: Write failing endpoint authorization tests**

Test missing token is 401, a different paired device receives 404/403 without revealing ownership, wrong printer/job pairing fails, the submitting device succeeds, and repeated terminal commands return an honest non-success state.

- [ ] **Step 2: Write failing Flutter client protocol tests**

Use the existing local fake server pattern to assert exact method/path/query/auth headers, response parsing, timeout, 401 mapping, and unsupported-action messages.

- [ ] **Step 3: Run both focused tests and verify failure**

Run:

```powershell
dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~JobControlEndpointTests
flutter test --no-pub test/windows_job_control_client_test.dart
```

Expected: FAIL because endpoints/client methods do not exist.

- [ ] **Step 4: Implement device-owned endpoints and Flutter client methods**

Authorize against the repository record before calling WinSpool. Use a single Dart command enum to build only the three allowed route suffixes; reuse pinned TLS and bearer-token construction.

- [ ] **Step 5: Run both focused tests and verify pass**

Run the Step 3 commands.

Expected: both PASS.

- [ ] **Step 6: Commit**

```powershell
git add windows_agent/src/UniversalPrint.Agent/Program.cs lib/services/windows_connector_service.dart lib/services/smb_service.dart windows_agent/tests/UniversalPrint.Agent.Tests/JobControlEndpointTests.cs test/windows_job_control_client_test.dart
git commit -m "feat(print): expose authorized Windows job controls"
```

### Task 5: Direct IPP State Tracking and Controls

**Files:**
- Modify: `lib/services/ipp_service.dart`
- Modify: `lib/services/app_controller.dart`
- Test: `test/ipp_job_control_test.dart`

**Interfaces:**
- Consumes: normalized mobile `PrintJobState` from Task 1.
- Produces: `IppJobReference { int? jobId; Uri? jobUri; }` on successful Print-Job.
- Produces: `IppJobStatus { PrintJobState state; List<String> reasons; int? pagesCompleted; bool terminal; }`.
- Produces: `IppService.getJobStatus`, `cancelJob`, `holdJob`, `releaseJob`, and parsed `operations-supported` capability flags.

- [ ] **Step 1: Write failing IPP codec/control tests**

Build byte fixtures for enum tag `0x23`, integer tag `0x21`, `job-uri`, `job-id`, multi-value `operations-supported`, completed/aborted/canceled states, unsupported hold/release, and a missing job after prior acceptance.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `flutter test --no-pub test/ipp_job_control_test.dart`

Expected: FAIL because enum decoding and job operations are absent.

- [ ] **Step 3: Extend the IPP codec and job operations**

Add operation constants `Get-Job-Attributes (0x0009)`, `Cancel-Job (0x0008)`, `Hold-Job (0x000C)`, and `Release-Job (0x000D)`. Decode integer/enum/boolean tags before UTF-8 string tags; prefer `job-uri` over `job-id` in operation attributes.

- [ ] **Step 4: Add phone-owned polling orchestration**

Track active IPP records while foregrounded for 15 minutes, resume on refresh, persist reasons/state, and map loss of visibility to `unavailable` rather than `completed`.

- [ ] **Step 5: Run the focused test and verify pass**

Run: `flutter test --no-pub test/ipp_job_control_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add lib/services/ipp_service.dart lib/services/app_controller.dart test/ipp_job_control_test.dart
git commit -m "feat(ipp): track and control supported print jobs"
```

### Task 6: Isolated Windows Office Renderers and Host Broker

**Files:**
- Create: `windows_agent/src/UniversalPrint.Shared/Models/RenderModels.cs`
- Create: `windows_agent/src/UniversalPrint.Host/Rendering/IOfficeRenderer.cs`
- Create: `windows_agent/src/UniversalPrint.Host/Rendering/LibreOfficeRenderer.cs`
- Create: `windows_agent/src/UniversalPrint.Host/Rendering/RendererBrokerServer.cs`
- Create: `windows_agent/src/UniversalPrint.RendererWorker/UniversalPrint.RendererWorker.csproj`
- Create: `windows_agent/src/UniversalPrint.RendererWorker/Program.cs`
- Create: `windows_agent/src/UniversalPrint.RendererWorker/WordRenderer.cs`
- Modify: `windows_agent/src/UniversalPrint.Host/App.xaml.cs`
- Modify: `windows_agent/src/UniversalPrint.Shared/Common/AgentConstants.cs`
- Modify: `windows_agent/UniversalPrint.Agent.slnx`
- Test: `windows_agent/tests/UniversalPrint.Agent.Tests/OfficeRendererTests.cs`

**Interfaces:**
- Produces: `IOfficeRenderer.Name`, `IsAvailableAsync`, and `RenderDocxAsync(string inputPath, string outputPath, TimeSpan timeout, CancellationToken)`.
- Produces: `RendererBrokerServer` on `AgentConstants.RendererPipeName`, accepting `RenderRequest { InputPath, OutputPath, TimeoutSeconds }` only from LocalSystem/current authenticated user.
- Produces: ordered selection Word worker then LibreOffice, returning `RenderResult { Success, Renderer, PdfPath, Error }`.

- [ ] **Step 1: Write failing renderer selection/isolation tests**

Use fake process/automation adapters to prove Word is preferred, LibreOffice is fallback, macro-enabled extensions are rejected, input/output live only in a unique private temp directory, timeout kills only the dedicated helper, existing Word processes are never enumerated/killed, invalid `%PDF-` output fails, and cleanup runs on every exit.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~OfficeRendererTests`

Expected: FAIL because renderer types do not exist.

- [ ] **Step 3: Implement renderer abstraction and LibreOffice process adapter**

Detect configured/common `soffice.exe`, use `--headless --convert-to pdf --outdir <private-dir>`, redirect output, apply timeout/cancellation, and validate the generated PDF header.

- [ ] **Step 4: Implement isolated Word worker and Host broker**

Build `UniversalPrint.RendererWorker.exe` as a separate console process using late-bound `Word.Application` creation; set visibility/alerts off, open read-only with macro execution disabled, export PDF, close only its document, and quit only its created application. `RendererBrokerServer` starts and kills only this worker on timeout, never a `WINWORD.EXE` process directly. The worker returns one JSON `RenderResult` on stdout and no document content in logs.

- [ ] **Step 5: Run the focused test and verify pass**

Run the Step 2 command.

Expected: PASS without requiring Word or LibreOffice installed.

- [ ] **Step 6: Commit**

```powershell
git add windows_agent/src/UniversalPrint.Shared/Models/RenderModels.cs windows_agent/src/UniversalPrint.Shared/Common/AgentConstants.cs windows_agent/src/UniversalPrint.Host/Rendering windows_agent/src/UniversalPrint.RendererWorker windows_agent/src/UniversalPrint.Host/App.xaml.cs windows_agent/UniversalPrint.Agent.slnx windows_agent/tests/UniversalPrint.Agent.Tests/OfficeRendererTests.cs
git commit -m "feat(host): add isolated local Office renderers"
```

### Task 7: Agent Render Broker, Secure HTTP API, and Flutter Render Client

**Files:**
- Create: `windows_agent/src/UniversalPrint.Agent/Rendering/IHostRenderClient.cs`
- Create: `windows_agent/src/UniversalPrint.Agent/Rendering/HostRenderClient.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/Program.cs`
- Modify: `windows_agent/src/UniversalPrint.Agent/UniversalPrint.Agent.csproj`
- Create: `lib/services/document_render_service.dart`
- Test: `windows_agent/tests/UniversalPrint.Agent.Tests/RenderEndpointTests.cs`
- Test: `test/document_render_service_test.dart`

**Interfaces:**
- Consumes: Host renderer broker and DTOs from Task 6.
- Produces: `GET /renderers` and authenticated `POST /render` for DOCX.
- Produces: `DocumentRenderService.listRenderers(PrintHost)` and `renderDocx(PrintHost, SelectedDocument)` returning `RenderedDocument { Uint8List pdfBytes; String renderer; }`.

- [ ] **Step 1: Write failing Agent render endpoint tests**

Test authentication, exact DOCX MIME/extension, ZIP signature, macro-enabled rejection, 35 MB limit, hostile filename handling, broker unavailable response, timeout, invalid broker PDF, response content type, renderer header, and temp cleanup.

- [ ] **Step 2: Write failing Flutter render-client tests**

Test pinned HTTPS request/auth, renderer discovery, valid PDF response, size ceiling, Bengali DOCX bytes preserved unchanged in upload, and clear unavailable/timeout errors.

- [ ] **Step 3: Run both focused tests and verify failure**

Run:

```powershell
dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter FullyQualifiedName~RenderEndpointTests
flutter test --no-pub test/document_render_service_test.dart
```

Expected: FAIL because render endpoints/clients do not exist.

- [ ] **Step 4: Implement Agent broker client and endpoints**

Accept the raw DOCX body with `Content-Type: application/vnd.openxmlformats-officedocument.wordprocessingml.document` and a sanitized `X-Document-Name` header. Copy uploads to a per-request Agent-owned workspace whose ACL grants only LocalSystem and the connected Host user, send only those paths to the local Host broker, validate returned PDF before streaming it, and delete both input/output in `finally`. `GET /renderers` returns renderer name/availability records and never launches Word.

- [ ] **Step 5: Implement Flutter `DocumentRenderService`**

Reuse `WindowsConnectorService` pinned client construction via a shared internal request helper rather than duplicating TLS logic.

- [ ] **Step 6: Run both focused tests and verify pass**

Run the Step 3 commands.

Expected: both PASS.

- [ ] **Step 7: Commit**

```powershell
git add windows_agent/src/UniversalPrint.Agent/Rendering windows_agent/src/UniversalPrint.Agent/Program.cs windows_agent/src/UniversalPrint.Agent/UniversalPrint.Agent.csproj lib/services/document_render_service.dart windows_agent/tests/UniversalPrint.Agent.Tests/RenderEndpointTests.cs test/document_render_service_test.dart
git commit -m "feat(docx): render Office documents through paired host"
```

### Task 8: Accurate DOCX Routing, Preview, and Explicit Fallbacks

**Files:**
- Modify: `lib/services/document_service.dart`
- Modify: `lib/main.dart`
- Modify: `lib/widgets/print_options_sheet.dart`
- Modify: `android/app/src/main/kotlin/com/universalprint/app/MainActivity.kt`
- Modify: `android/app/src/main/AndroidManifest.xml`
- Create: `android/app/src/main/res/xml/shared_document_paths.xml`
- Modify: `lib/services/shared_intent_service.dart`
- Test: `test/docx_print_routing_test.dart`

**Interfaces:**
- Consumes: `DocumentRenderService` from Task 7 and artifact store from Task 1.
- Produces: explicit DOCX routes `accurateWindows`, `externalOfficeApp`, and `textOnlyFallback`.
- Produces: Android method-channel action `openDocumentExternally` using a temporary `content://` URI with read permission.

- [ ] **Step 1: Write failing routing/widget tests**

Test that paired renderer is preferred, Bengali DOCX uploads without local text conversion, preview uses returned PDF, unavailable renderer offers external Office app, text-only conversion requires explicit confirmation, missing external handler is explained, and final submitted PDF is retained with the record.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `flutter test --no-pub test/docx_print_routing_test.dart`

Expected: FAIL because accurate routes and UI are absent.

- [ ] **Step 3: Implement route selection and progress/error UI**

Change DOCX type copy from unconditional `text-only conversion` to route-aware copy. Do not call existing `extractDocxText` unless the user explicitly chooses the fallback.

- [ ] **Step 4: Implement safe Android external-open fallback**

Use the app's cache directory and FileProvider/content URI; grant one-time read permission, restrict to DOCX MIME, and clean stale files with the existing shared-import policy.

- [ ] **Step 5: Run the focused test and verify pass**

Run: `flutter test --no-pub test/docx_print_routing_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add lib/services/document_service.dart lib/main.dart lib/widgets/print_options_sheet.dart lib/services/shared_intent_service.dart android/app/src/main/kotlin/com/universalprint/app/MainActivity.kt android/app/src/main/AndroidManifest.xml android/app/src/main/res/xml/shared_document_paths.xml test/docx_print_routing_test.dart
git commit -m "feat(docx): add accurate preview and explicit fallbacks"
```

### Task 9: History Controls, Retry, Print Again, and Honest Status UI

**Files:**
- Modify: `lib/screens/tabs/history_tab.dart`
- Modify: `lib/main.dart`
- Modify: `lib/services/app_controller.dart`
- Modify: `lib/widgets/app_action_menu.dart`
- Test: `test/print_history_actions_test.dart`

**Interfaces:**
- Consumes: job models/artifacts from Task 1, Windows controls from Task 4, and IPP controls from Task 5.
- Produces: controller methods `availableActions(PrintRecord)`, `controlRecord(PrintRecord, PrintJobAction)`, `retryRecord(PrintRecord)`, and `refreshRecord(PrintRecord)`.

- [ ] **Step 1: Write failing history action tests**

Test state/destination capability matrices; confirmation for cancel/pause/resume; optimistic `requested` detail followed by authoritative reconciliation; new child record on retry/print-again; same saved options/PDF; expired artifact shows `Choose file again`; Android records expose no controls; unsupported IPP action remains unchanged.

- [ ] **Step 2: Run the focused test and verify failure**

Run: `flutter test --no-pub test/print_history_actions_test.dart`

Expected: FAIL because action orchestration/UI does not exist.

- [ ] **Step 3: Implement controller orchestration**

Dispatch by destination kind, verify artifact before retry, create child record before submission, and update only from authoritative responses. Keep existing legacy records read-only except clear-history.

- [ ] **Step 4: Implement history action menu and source-aware status copy**

Display `Printer reported completed`, `Left queue; completion unconfirmed`, `Submitted; tracking unavailable`, or `Handed to Android` exactly as defined. Add source and last-checked text without implying physical output.

- [ ] **Step 5: Run the focused test and verify pass**

Run: `flutter test --no-pub test/print_history_actions_test.dart`

Expected: PASS.

- [ ] **Step 6: Commit**

```powershell
git add lib/screens/tabs/history_tab.dart lib/main.dart lib/services/app_controller.dart lib/widgets/app_action_menu.dart test/print_history_actions_test.dart
git commit -m "feat(history): control retry and reprint tracked jobs"
```

### Task 10: Focused Integration Verification and Documentation

**Files:**
- Modify: `README.md`
- Modify: `windows_agent/README.md`
- Modify: `docs/windows_connector_api_contract.md`
- Modify only if integration defects require it: files touched in Tasks 1–9

**Interfaces:**
- Consumes: all prior task interfaces.
- Produces: documented renderer requirements, endpoint contract, supported control matrix, retention limits, and honest status definitions.

- [ ] **Step 1: Run the complete focused Flutter set**

Run:

```powershell
flutter test --no-pub test/print_record_and_artifact_store_test.dart test/windows_job_control_client_test.dart test/ipp_job_control_test.dart test/document_render_service_test.dart test/docx_print_routing_test.dart test/print_history_actions_test.dart
```

Expected: all focused tests PASS.

- [ ] **Step 2: Run the complete focused .NET set**

Run:

```powershell
dotnet test windows_agent/tests/UniversalPrint.Agent.Tests/UniversalPrint.Agent.Tests.csproj --no-restore --filter "FullyQualifiedName~PrintJobRepositoryTests|FullyQualifiedName~JobControlTests|FullyQualifiedName~JobControlEndpointTests|FullyQualifiedName~OfficeRendererTests|FullyQualifiedName~RenderEndpointTests"
```

Expected: all focused tests PASS.

- [ ] **Step 3: Run targeted static/build verification**

Run:

```powershell
dart analyze lib
dotnet build windows_agent/UniversalPrint.Agent.slnx --no-restore
flutter build apk --debug --no-pub
```

Expected: analyzer exits 0, .NET solution builds, and debug APK builds. Do not run the unrelated 108-test Flutter suite.

- [ ] **Step 4: Perform a local fake-renderer integration check**

Start the Agent with a test data directory and fake Host renderer, submit a DOCX fixture, verify returned `%PDF-`, submit/control a fake-owned job, and confirm history preserves source/state/device ownership. This check must not require installed Word, LibreOffice, or a physical printer.

- [ ] **Step 5: Update documentation**

Document Word Host requirement, optional LibreOffice path, DOCX fallback behavior, job-action support by destination, seven-day/20-file/200 MB retention, and the distinction between printer-reported completion and physical output.

- [ ] **Step 6: Commit**

```powershell
git add README.md windows_agent/README.md docs/windows_connector_api_contract.md
git commit -m "docs: explain Office rendering and tracked job controls"
```

