# Changelog

All notable changes to **Dux Mail** (`dux-mail`, formerly **DankMail** — `dmail` daemon, `dmail mcp` server, Quickshell UI, and the **Dux Mail** `dankmailUnread` Dux Shell companion) are documented in this file.

## [0.11.1] - 2027-01-02

### Fixed — Tables and Text Boxes in Attachment Previews (Parity with `dux-files`)
- **Images in table cells** (Markdown, HTML, Word and OpenDocument) show after their table instead of being dropped. A table that only lays out images shows just the images.
- **HTML tables:** line breaks and paragraphs inside a cell no longer join words.
- **Word tables:** tabs inside a cell are kept, and a text box in a cell shows once instead of twice.
- **OpenDocument:** paragraphs of a text box stay apart, tabs in table cells are kept, and the alt text of an image no longer shows as body text or inside spreadsheet cells.

## [0.11.0] - 2027-01-01

### Added — Selection Across Blocks in Attachment Previews
- **Document and slide previews (`PreviewBlockSelection.qml`):** a drag now selects across headings, paragraphs, lists, quotes, code and tables instead of stopping at the end of one paragraph, and scrolls past the edge. Double click takes a word, a third click the block, `Shift`+click extends the selection. Tables in between are selected whole and copied as TSV; lists and quotes keep their markers.
- `Esc` and *Clear selection* now also work in document and slide previews.
- `Up`/`Down` scroll text, documents, tables and slides in the large view; `PageUp`/`PageDown` also work in tables.

### Fixed — Attachment Preview Readers & Viewers (Parity with `dux-files`)
- **Spreadsheets:** XLSX dates and times show as dates instead of serial numbers, and decimals as `1.1` instead of `1.1000000000000001`. A `+` after the row total says when the file has more rows than the preview reads.
- **Word, OpenDocument and RTF:** numbered lists keep their numbers; text box paragraphs stay apart; text deleted with change tracking is hidden; images and headings inside ODT lists are kept; RTF smart quotes, dashes and non-breaking spaces are kept, and its code page is respected.
- **Slides (PPTX and ODP):** the title comes from the title placeholder, not from the first text box.
- **Markdown and HTML:** text inside Markdown HTML blocks and blocks inside list items are no longer dropped, YAML front matter no longer shows as a heading, code and images in HTML lists and quotes are kept, and `&nbsp;` no longer joins words.
- **Encodings:** HTML and CSV files that are not UTF-8 show their accented letters.
- **Viewers:** `#links` jump to their heading; tabs and repeated spaces are kept; documents and tables keep their place and sort when the file is refreshed; images decode near the size they are shown at; long document tables offer *Show more rows*; a line too long to show whole says so, and *Next lines* no longer opens an empty page after it.

## [0.10.1] - 2026-12-25

### Fixed — Attachment Preview Selection & Copy Parity with `dux-files`
- **Document and slide previews (`PreviewSelectableText.qml`, `PreviewRichText.qml`, `PreviewDocument.qml`, `PreviewSlides.qml`):**
  - `Ctrl+A` with the cursor inside a paragraph, quote, list item, code block or the speaker notes now selects the whole document or slide instead of that block alone.
  - `Ctrl+C` inside a block goes through the app's copy path (`dms cl copy`, with the *Copied selection* notice) instead of Qt's own clipboard.
  - Only the focused block keeps a selection, so what is highlighted is what gets copied; *Select all* now shows as a real text selection in every block.
- **PDF text without poppler (`PreviewPdf.qml`):** when `pdftotext` is not installed, *Copy current page* and *Copy all pages* read the text with Qt's PDF engine through a hidden `PdfSelection` (a few pages per turn, capped at 2 MB). *Copy all pages* used to copy only the current page in that case.
- **Selected text (`PreviewView.js`, `DankMailService.copyText`):** Qt line separators (`U+2028`) are copied as line breaks.

## [0.10.0] - 2026-12-25

### Added — `dux-qt-runtime`, Rich Composer, External Mail Openers, Link & Image Copy
- **Embedded `dux-qt-runtime` loader (`core/cmd/dmail/runtime.go`, `dmail qs`):** Loads `libdux-qt-runtime.so.0` directly via `dux-go/qtruntime` (`CGO_ENABLED=0`, `purego`) with automatic fallback to `qs` (overridable via `DMAIL_RUNTIME=qtruntime|qs|auto`). AUR packages now depend on `dux-qt-runtime`.
- **Rich composer & draft editor (`ComposeModal.qml`, `core/internal/mailmime/markdown.go`, `RichBodyView.qml`):**
  - Unified `goldmark` Markdown-to-HTML renderer with segmented `Markdown | HTML | Plain text` format selector, assisted format conversion (`mail.convertFormat`) with `Keep original` / `Undo` banner, `Edit | Split | Preview` views, syntax highlighting, `Ctrl+Z`-preserving formatting helpers, and right-click Cut/Copy/Paste/Select all context menu.
  - Chunked rich body rendering (`BodyFormatter.formatBlocks` / `splitHtmlBlocks` + `RichBodyView.qml`) with incremental `ListModel` diffing so large Markdown/HTML drafts and long emails stay well below Qt Quick's `QQuickTextEdit` 10,000-char `largeTextSizeThreshold` and never drop sections above tables.
  - Drafts view now shows `Cc`/`Bcc`, formatted body, inline attachment preview, double-click to edit, and preserves reply threading (`In-Reply-To` / `References`) when sending reply drafts.
- **External mail openers with browser profile matching & Nimbra support (`core/internal/externalopen`, `handlers_external.go`, `SettingsModal.qml`):**
  - Choose where to open threads externally (web browser with automatic Chromium/Firefox profile matching by account email and per-account override, Nimbra via native `nimbra://message/%3C<rfc822_message_id>%3E` deep links with `.eml` fallback, Thunderbird, Evolution, or system `.eml` handler) via a one-click picker (`O` or top bar) and persistent defaults in Settings.
  - Fetches raw RFC 822 `.eml` messages on demand from Gmail, Microsoft Graph, and IMAP into a `0600` cache.
- **Email-body & attachment preview context menus, Select All, and clipboard improvements (`DankContextMenu.qml`, `handlers_attach.go`, `Preview*.qml`):**
  - Right-click any email body or preview to open/copy links (unwrapping Google redirects), copy selection (stripping `U+200B` soft breaks), select all, or copy all text/table/slides.
  - Synced `core/internal/previewdoc` and QML preview viewers (`PreviewDocument`, `PreviewTable`, `PreviewSlides`, `PreviewPdf`, `PreviewText`, `PreviewFindBar`, `PreviewOutline`) with `dux-files`.
  - New `clipboard.copyText` and `clipboard.copyImage` IPC handlers write directly via stdin to `dms cl copy` (normalizing raster images to `image/png` so Chromium/Wayland paste reliably); standalone and embedded document/slide images can be copied via toolbar, right-click, or `Ctrl+C`.
  - Fixed PDF selection copying into Dux Shell clipboard (`Ctrl+C` shortcut override), added PDF deselection (plain left-click, `Esc`, toolbar button, context menu), and backed *Copy current page* / *Copy all pages* with `attachment.extractPdfText` (`pdftotext`) to avoid Qt 6 QML's unexposed `QPdfSelection` return type.
- **General UI polish (`TriageWindow.qml`):** Tooltips across action buttons, resizable persisted thread-list divider, triage keyboard shortcuts (`J/K/C/R/F/E/#/S/U/O///Ctrl+W`), clear-search button, Sent direction indicators, keyboard-navigable recipient autocomplete, and inline confirmations before discarding/deleting drafts or accounts.

## [0.9.1] - 2026-12-17

### Fixed — Recipient Validation & Quick Forward Focus
- **Quick-forward recipient validation (`quickshell/Common/Recipients.js`, `TriageWindow.qml`):** Picking a contact suggestion in Quick Forward no longer appends a trailing `", "` while keeping focus in the recipient field (which invited typing the note into `To`), moving focus directly to the note box instead. Before queueing a forward, `Recipients.parseRecipientList` validates every comma/semicolon-separated address and displays an inline localized error (`Invalid recipient address: %1`) instead of letting malformed text reach Gmail's API (`400 Invalid To header`).
- **Daemon recipient validation (`core/cmd/dmail/handlers.go`):** `ops.compose` and `ops.forward` now validate `To`/`Cc`/`Bcc` addresses via `net/mail.ParseAddress` (and reject header-breaking newlines or dotless domains) before downloading attachments or enqueueing a `PendingOp`.

## [0.9.0] - 2026-12-15

### Added — Easier Attachments: Desktop File Chooser, Drag and Drop, Paste
- **Desktop portal file chooser (`files.pick`, `files.saveAs`, `core/cmd/dmail/handlers_attach.go`):** The attach button (composer and quick reply), "Save as…" on an attachment and the OAuth JSON pickers now ask `org.freedesktop.portal.FileChooser` through `dux-go/portal`, so they open the desktop's chooser (Dux Files when it is the FileChooser backend, otherwise GTK/KDE) with sorting, preview and bookmarks. Without a portal the built-in picker opens as before. "Save as…" writes to the exact file confirmed in the save dialog (`attachments.saveAs` accepts `destPath`).
- **Drag and drop (`Widgets/AttachDropArea.qml`):** Files dropped on the composer or the quick reply are attached; a highlighted "Drop to attach" layer shows while dragging. Web links are not fetched and are reported instead.
- **Paste screenshots and copied files (`clipboard.attach`):** `Ctrl+V` in the message body attaches files copied in a file manager (`x-special/gnome-copied-files`, `text/uri-list`) or an image on the clipboard (PNG/JPEG/WebP, saved as "Screenshot YYYY-MM-DD HH.MM.SS" in `~/.cache/duxmail/pasted`, `0600`, kept 30 days). Ordinary text pastes as before. The clipboard is read with `dux-go/wlclipboard` (Wayland data-control), no `wl-paste` needed.

### Changed
- Go toolchain requirement raised to 1.27 (for `github.com/duxlabs-dev/dux-go`); the AUR recipes now build-depend on `go>=2:1.27`.

## [0.8.4] - 2026-12-12

### Fixed — Drafts Visibility After Window Reopen & Recipientless Drafts
- **Stale search query hiding drafts after reopening the window (`TriageWindow.qml`):** `searchField` is recreated when `TriageWindow` is hidden and reopened (`LazyLoader`), while `DankMailService.searchQuery` stayed populated in the singleton. The search input looked empty, yet `refreshDrafts()` still sent the old `query` to `drafts.list`, causing the Drafts view to appear empty across all accounts. `searchField` now clears `DankMailService.searchQuery` on creation; clicking the Drafts chip also avoids firing a duplicate `refreshDrafts(true)` call, and `draftRow.selected` / attachment visibility coerce cleanly to boolean (`!!`).
- **Recipientless drafts in the DankBar companion (`dms-plugin/DankmailWidget.qml`):** Drafts with no `To` recipients serialize `"to": null`, so `Array.isArray(t.to)` evaluated to `false` and rendered them without the "Draft" label and with an empty sender avatar. Draft detection now checks `root.mailboxView === "drafts"` in addition to `Array.isArray(t.to)`.

## [0.8.3] - 2026-12-10

### Fixed
- **"database is locked (517)" on bulk actions (`core/repo/repo.go`):** Transactions now `BEGIN IMMEDIATE` (`_txlock=immediate`). The queue's optimistic apply read the threads and then wrote; if sync committed in between, SQLite failed the write with `SQLITE_BUSY_SNAPSHOT`, which `busy_timeout` cannot retry. Whole-view actions over thousands of threads hit that window reliably.

### Added — Forward With or Without Attachments, Whole-View Bulk Actions & Draft Autosave
- **Forward attachments toggle (`TriageWindow.qml`, `core/cmd/dmail/handlers.go`):** When the latest message has attachments, the quick-forward area shows a chip ("With N attachments · size" / "Without attachments"), on by default. `ops.forward` accepts `includeAttachments`: the daemon downloads each attachment into the `0600` attachment cache (`forwardAttachments`) and queues the compose with those files; if any attachment cannot be fetched the forward fails instead of going out without it. Older callers (and `dmail mcp`'s `forward_thread`) keep the text-only behaviour.
- **Select all in this view (`threads.ids`, `repo.ListThreadIDs`):** "Select all" still covers the loaded rows; when the view has more pages a "Select all in this view" chip extends the selection to every cached thread of the view (same filters as `threads.list`, no 500-row cap), so archive, mark read, trash, spam and labels apply to the whole view, with the usual 40-second undo.
- **Draft autosave (`ComposeModal.qml`, quick reply in `TriageWindow.qml`):** The composer and the quick reply save a draft 3 seconds after typing stops, when the composer closes (including the close button) or is reused for another message, and when the reply is left (switching threads). Previously closing the composer or switching threads dropped unsaved text. Sending, discarding or moving the reply to the full composer clears the pending save; a save still in flight when a message is sent or discarded deletes the draft it created, and edits made while a save runs are chained onto the draft id it returns. Autosaves leave a half-typed address in the recipient field untouched.
- **Mark all as read in any view:** The `done_all` header button, previously spam-only and limited to loaded rows, now appears in every view (except drafts) with nothing selected and marks every unread thread of the view as read via `threads.ids {unread: true}`.

## [0.8.2] - 2026-12-05

### Fixed — MCP Elicitation Compatibility (`dmail mcp`)
- **Explicit two-step approval override (`--no-elicitation` / `DMAIL_MCP_NO_ELICITATION`):** Added `mcp.Options.DisableElicitation`, the `--no-elicitation` CLI flag, and the `DMAIL_MCP_NO_ELICITATION` environment variable so MCP hosts that advertise `capabilities.elicitation` without rendering interactive dialogs can always use the two-step `approval_required` + `confirm_gmail_action` flow.
- **Strict form-elicitation capability detection (`core/internal/mcp/server.go`):** `supportsFormElicitation` now distinguishes MCP `2025-11-25` URL-only clients (`{"url":{}}`) and explicit `form: null/false` from form-capable hosts (`{}` or `{"form":{}}`), preventing false interactive elicitation attempts.
- **Automatic fallback on unsupported `elicitation/create` (`core/internal/mcp/gmail_bridge.go`):** If a host returns JSON-RPC `-32601` (method not found) or `-32602` (invalid params) on the first `elicitation/create` round, `dmail mcp` disables interactive elicitation for the session and falls back cleanly to `approval_required` + `confirm_gmail_action` instead of failing the tool call.

## [0.8.1] - 2026-12-05

### Fixed — Attachment Preview Layout & Long Slide Decks
- **Narrow-pane table overflow (`PreviewDocument.qml`, `PreviewSlides.qml`):** Clipped embedded tables inside their rounded container and added automatic horizontal scrolling (`Flickable`, themed horizontal `ScrollBar`, and touchpad / horizontal wheel / `Shift+wheel` support) when column widths exceed the pane width, while keeping 2–3 column tables and Large View flush with no scrollbar. Unified column counting across headers and rows and raised the minimum legible column width to `80 px` (also clamped nested list width in narrow panes).
- **Full-canvas slide images & long PPTX/ODP decks (`PreviewSlides.qml`, `core/internal/previewdoc`):** Single-image slides now fill the full slide canvas (`PreserveAspectFit`, centered) instead of being capped at `640 × 380 px`; mixed text+image slides expand up to `1120 px` wide and `85%` of viewport height. Raised the embedded image extraction limit for presentations (`maxSlideImgs`) to `200` so long image-based decks do not render blank after slide 32.

## [0.8.0] - 2026-12-05

### Added — Embedded Rich Attachment Previewer (Side Pane & Large View)
- **Side preview pane & Large View overlay (`AttachmentPreviewPane.qml`, `AttachmentPreviewOverlay.qml`, `TriageWindow.qml`):** Clicking a supported attachment chip opens a resizable right-hand preview pane next to the email reader (with a draggable 6 px splitter) and supports expanding to a full-window Large View (`F4` or expand button). Pressing `Esc` closes the find bar first, then Large View, then the side pane (with modal `Escape` shortcuts scoped to visible windows to avoid Qt shortcut ambiguity).
- **One-click external open preserved:** Every attachment chip keeps a dedicated `open_in_new` button (launch directly in the default external app from temporary cache without saving to disk) alongside `download` (Save as…), while unsupported formats fall back directly to opening externally.
- **Zero-dependency Go document & table parser (`core/internal/previewdoc`):** Parses Markdown, HTML (sanitized, blocking scripts/iframes/remote assets), DOCX/ODT/RTF documents, CSV/TSV/XLSX/ODS multi-sheet spreadsheets, PPTX/ODP slides with speaker notes, and paginated plain text/code with strict ZIP/size/block bounds and zero new entries in `core/go.mod`.
- **Daemon IPC endpoints (`core/cmd/dmail/handlers.go`):** Added `attachments.previewText` and `attachments.previewRich` backed by the `0600` temporary attachment cache (`ensureAttachmentCached`).
- **Modular QML viewers & optional Qt6 probes:** Added `PreviewView.js`, `PreviewPdf`, `PreviewMedia`, `PreviewText`, `PreviewHighlighter`, `PreviewDocument`, `PreviewTable`, `PreviewSlides`, and runtime capability probes (`PdfService`/`PdfProbe`, `MediaService`/`MediaProbe`, `SyntaxService`/`SyntaxProbe`) so `QtQuick.Pdf`, `QtMultimedia`, and `org.kde.syntaxhighlighting` unlock PDF outline/search, audio/video playback, and code highlighting when installed while degrading cleanly when absent.
- **Translations & documentation:** Added full English source strings and `es`/`pt` translations for all 24 attachment-preview UI keys, updated `README.md` with full format/shortcut/dependency documentation, and listed optional Qt6 preview packages in AUR `optdepends`.

## [0.7.3] - 2026-12-01

### Added — GUI Client 2 (Gmail MCP) Setup & Default `mailto:` Handler
- **In-app Client 2 setup (`Settings → AI / MCP`):** Import `client_secret_*.json` (browse or drag-and-drop) or paste Client ID/Secret, authorize Gmail accounts in the browser, disconnect MCP tokens without affecting desktop mail, and test `gmailmcp.googleapis.com` connectivity via new daemon IPC endpoints (`mcp.auth.setup`, `mcp.auth.start`, `mcp.auth.complete`, `mcp.auth.test`, `mcp.auth.logout`).
- **Default mail app & RFC 6068 `mailto:` support:** Declared `MimeType=x-scheme-handler/mailto;` and `Exec=dmail show %u` in `org.arqueon.duxmail.desktop`, added RFC 6068 `mailto:` parsing to pre-fill `ComposeModal` (preserving `+` subaddresses), and added one-click default mail toggles (`Settings → General`, `dmail default-mail [status|set]`, `make set-default-mail`).

## [0.7.2] - 2026-12-01

### Added — In-App & Plugin Onboarding (`dmail`, Dependencies, Accounts vs. Gmail MCP)
- Added read-only `mcp.status` IPC handler in `dmail` (`core/cmd/dmail/mcp_auth.go`, `handlers.go`) sharing the open daemon SQLite connection safely and returning Client 2 + per-account `gmailmcp` readiness without exposing secrets.
- Added **Settings → AI / MCP** (`quickshell/Modals/SettingsMCPPage.qml`) showing live Client 2 & per-account readiness, Client 1 vs. Client 2 separation, copyable CLI commands (`dmail mcp auth setup/login/test`, `claude mcp add`), and Google Cloud Console links, plus a Gmail wizard dual-OAuth callout in `AccountAddModal.qml` and complete `en`/`es`/`pt` translations.
- Added `dms-plugin/StartupCheck.qml` to detect missing `dmail` on plugin activation and surface AUR/source install + dependency instructions immediately.
- Added stopped-daemon install links and empty-accounts OAuth/MCP onboarding directly inside `DankmailWidget.qml`'s popout and expanded `DankmailSettings.qml` (+ Spanish translations) into a 3-step guide covering `dmail` + dependencies install, Desktop OAuth accounts (Client 1), and Gmail MCP (Client 2).

### Changed — Plugin Display Name, Registry Metadata & Documentation
- Renamed the Dux Shell plugin display name in `dms-plugin/plugin.json` (`0.7.2`) to **Dux Mail** (preserving internal ID `dankmailUnread` for seamless upgrades), updated its description to lead with the widget while requiring the full Dux Mail app, and clarified install/dependencies + dual-OAuth steps across `README.md`, `dms-plugin/README.md`, `docs/gmail-setup.md`, and `docs/gmail-mcp-setup.md`.

## [0.7.1] - 2026-11-30

### Added — About Page & Daemon Build Metadata
- Added [SettingsAboutPage.qml](quickshell/Modals/SettingsAboutPage.qml), General/About tabs and `Escape` shortcut in `SettingsModal.qml`, and an info (`ⓘ`) action button in `TriageWindow.qml` top bar, with complete `en`, `es`, and `pt` translations.
- Exposed `Commit` and `BuildTime` in `DaemonStatus` (`system.status` IPC and HTTP `/status`) alongside `Version`, `apiVersion`, IPC capabilities, account count, and one-click diagnostics copy.

### Fixed — Dux Shell Plugin Theme Compliance (`dankmailUnread`)
- Replaced hardcoded pixel sizes (`Theme.fontSizeSmall - 1`, `accountStripWidth`, `popoutWidth`, `popoutHeight`) in `dms-plugin/DankmailWidget.qml` with DMS 2.0 `Theme` tokens (`Theme.fontSizeXSmall`, `Theme.spacingXS + Theme.spacingXXS`, `Theme.listItemHeight * 8`, `Theme.listItemHeight * 9 + Theme.spacingL`).
- Refined `dms-plugin/plugin.json` (`0.7.1`) description to lead with the bar widget while highlighting the required Dux Mail multi-account desktop app.

## [0.7.0] - 2026-11-30

### Added — Official Google Workspace Gmail MCP Gateway (Phase 2)
- **Compliance-first Gmail MCP routing:** Routed Gmail accounts in `dmail mcp` through Google's official Workspace Gmail MCP gateway (`gmailmcp.googleapis.com/mcp/v1` and `/mcp/v1self`) instead of wrapping REST API or IMAP responses for LLMs. Non-Gmail providers (Microsoft Graph, IMAP/SMTP) continue using the `dmail` daemon IPC bridge.
- **Dual OAuth client separation:** Separated interactive desktop mail sync OAuth (`gmail.modify`) from dedicated AI-agent OAuth (`dmail mcp auth setup|login|status|test|logout`) storing `agent-client-secret-dankmail.json` and per-account `mcp-agent-tokens.json` (with keyring + `0600` file fallback for headless/SSH execution).
- **MCP `2026-07-28` / SEP-2243 protocol & HITL safety:** Implemented MCP streamable HTTP (`Accept: application/json, text/event-stream`), `MCP-Protocol-Version: 2026-07-28`, `inputRequiredResult` elicitation handling with explicit `confirm_gmail_action` fallback for Google Workspace human-in-the-loop operations, stateless MRTR metadata propagation, and omitted-page-aware pagination.
- **Standalone agent execution (`--no-daemon`):** Enabled Gmail-only MCP sessions (e.g., remote agent servers like Hermes without a desktop daemon or SQLite cache) via `dmail mcp --mode draft --gmail-endpoint v1self --no-daemon`.
- **Dual OAuth setup documentation:** Updated `README.md`, `docs/gmail-setup.md`, and `docs/gmail-mcp-setup.md` with step-by-step instructions explaining both OAuth clients (`Desktop Mail` vs `dmail mcp`).

### Improved — Performance, Quota & Resilience (Phase 1)
- **SQLite & denormalized search/query optimizations:** Added schema indexes and denormalized thread fields (`core/repo/denorm.go`), optimized thread queries (`core/repo/threads_queries.go`), and moved non-blocking search filtering forward (`core/repo/search.go`, Quickshell `ThreadSearch.js`).
- **Orphaned pending-op recovery & Gmail batching:** Automatically recovers orphaned `pending_ops` left `inflight` across daemon restarts (`core/internal/sync/executor.go`), adds Gmail quota/usage tracking (`core/internal/provider/gmail/usage.go`) and `batchModify` support, and optimizes archive-history lookups (`core/cmd/dmail/archived.go`).
- **IPC & MCP transport efficiency:** Reduced IPC round-trip overhead and tightened server-side tool execution paths (`core/internal/ipc/client.go`, `core/internal/mcp/`).

### Changed — Dux Shell Plugin & Packaging Metadata
- Updated `dms-plugin/plugin.json` (`0.7.0`), `dms-plugin/README.md`, and `packaging/aur/*/PKGBUILD` descriptions to reflect Dux Mail as a complete multi-account Linux mail application (Go daemon, Quickshell UI, labels, rich Markdown/HTML composer, and native MCP server) paired with the `dankmailUnread` Dux Shell bar companion.

## [0.6.4] - 2026-11-24

### Changed
- **Thinner selection border (`TriageWindow.qml`)**: the selected thread/draft row border goes from 2 px to 1 px (`selectionBorderWidth`), and the account-color strip is now inset by the border on the left, top, and bottom instead of only on the left, so it no longer paints over the border at the row's corners. The strip narrows by the border width while selected, keeping its right edge — and the row content — in place.

## [0.6.3] - 2026-11-24

### Changed
- **dcal aesthetic alignment (`TriageWindow.qml`, `Widgets/DankTooltip.qml`)** — approved via `.revision/estetica-dcal-2026-11-23.md` (8/8):
  - Selected thread and draft rows now use the dcal selection pattern: soft `primaryBackground` tint + 2 px `Theme.primary` border (replacing the flat `surfaceSelected` fill), with the account strip inset so the border reads uniformly.
  - Header and label panel are translucent dcal-style veils (`surfaceContainer` at 0.5 / 0.6 over the window surface) instead of solid fills.
  - Filter chips, the Labels chip, label-tree rows, and the message-step chips use the dcal active pattern: `primaryHover` tint (primary α 0.12) with `Theme.primary` Medium text instead of solid `primaryContainer`.
  - Unread threads show a quiet 8 px `Theme.primary` dot beside the sender name, in addition to the bold weight.
  - Tooltips switched to the dcal look: `surfaceContainerHigh` surface, `cornerRadius` 12, faint `outlineLight` border, surface text, and a 200 ms fade-in.
  - Region separators softened from `outlineMedium` to `outlineLight` (outlineMedium stays reserved for menu/toast borders).
- **dcal aesthetic alignment, Dux Shell popout (`dms-plugin/DankmailWidget.qml`)**: Inbox/Starred/Drafts tabs use the same dcal pattern (primary tint α 0.12 with primary Medium text instead of a solid primary fill); thread rows get a primary state layer (hover α 0.08 / press α 0.12, 100 ms OutCubic) instead of a surface hover; and each row now carries a Gmail-style sender avatar (initial over a stable per-sender accent derived from `Theme.accents`, mirroring the app's `senderColor` hash without hard-coded hexes) plus a 6 px account-color strip reusing the account-dot accent function.
- **Richer body rendering (`Common/BodyFormatter.js`, `TriageWindow.qml`, `ComposeModal.qml`)**: `format()` now accepts validated presentation tokens and the four render call sites pass them from the live theme — headings render in `Theme.primary`; fenced code blocks get a `Theme.surfaceContainer` background plus the theme's monospace family and size; inline code and `[image: …]` chips use the monospace family; tables drop the HTML4 1 px grid for a borderless layout with a `Theme.surfaceContainerHigh` tinted header row; and nested quote chains indent progressively (16 + 8 px per level) so reply histories read as a staircase. All options validate the same way as the existing colors and degrade cleanly when absent.
- **Icon family alignment with dcal / DankCalendar (`quickshell/assets/duxmail.svg`, `quickshell/assets/duxmail-tray.svg`)**: redesigned the app and tray icons as siblings of `dankcalendar.svg` / `dankcalendar-tray.svg` — same 64×64 canvas, light `#F5F0FF→#D0BCFF` gradient body, `#553C9A` header band, purple envelope-fold chevron, and a `#44337A` accent square echoing the calendar's highlighted "today" cell. Replaces the solid blue tile with red notification dot.

### Fixed
- **Reading pane clipped lines mid-word at the right edge (`TriageWindow.qml`)** — the actual root cause of the long-standing "text overflows to the right" report, which only showed at certain window widths. The preview column's implicit width was driven by its members' unwrapped implicit widths: the subject row (~667 px), the from-line chip row (~922 px), and the horizontally-scrolling message-selector flickable all reported their full unwrapped content as their layout preferred size. The column layout then never shrank below that poisoned value, every fillWidth sibling — including the body flickable — inherited it, and the editor rendered wider than the visible pane, clipping every line mid-word at the window edge (verified by OCR of the live window: 372 text rows ended exactly at the window edge; after the fix, zero). Fixes: `Layout.preferredWidth: 0` on the subject row, from row, message-selector, recipients, and attachments flickables (content-sized rows must never set the column's preferred width); `Layout.minimumWidth: 0` on the body and draft flickables; and the body/draft editors now use a fixed `x: Theme.spacingL` offset instead of centering against the content item, whose width can lag window resizes. Verified end-to-end with a qml6 layout harness, live geometry dumps, and OCR + pixel analysis of the captured window.
- **Long-token body wrapping (`quickshell/Common/BodyFormatter.js`)**: message bodies containing unbroken tokens (raw URLs, tracking IDs, base64 blobs, ASCII tables) overflowed past the right edge of the reading pane because Qt word wrap never splits a single token and the pane has no horizontal scroll. Inserted zero-width break opportunities (U+200B, a mandatory UAX #14 break point honored by Qt) every 24 characters into unbroken runs of 48+ characters, across paragraphs, inline `<code>` spans, and `<pre>` blocks. Display text only — `href` targets and other attributes stay byte-exact, and softening is idempotent for nested quotes. Additionally, fenced code blocks now render with `white-space:pre-wrap` because Qt lays out `<pre>` as non-wrapping, so pre-formatted lines overtook the pane edge regardless of break points. Verified empirically against Qt 6.12 (`qmlscene` harness): TextEdit honors U+200B in paragraphs, inline code, and table cells; real re-rendered bodies of three marketing emails now measure within the pane width.

## [0.6.2] - 2026-11-23

### Fixed
- **Draft attachment preservation & fail-closed MIME**:
  - Preserved `messageId` and `attachmentId` on `provider.AttachmentFile`, `gmail.draftItem`, and `drafts.MergeRemote` (reconciling local file paths on disk when still present).
  - Added synchronous outgoing attachment hydration (`hydrateOutgoingAttachments`) before `ops.compose`, `ops.reply`, and `drafts.save`, downloading remote draft attachments to local cache when needed and refusing to save or send (or delete the draft) if an attachment cannot be resolved or has an empty payload.
  - Made `mailmime.resolveAttachment` fail closed when both `Path` and `Data` are missing so 0-byte attachments can never be silently MIME-encoded and sent.
- **Direct attachment opening & error visibility (`TriageWindow.qml`, `ComposeModal.qml`, `DankMailService.qml`)**:
  - Extended `attachments.open` to open local file paths and draft attachments directly without requiring `threadId`.
  - Made attachment chips clickable inside draft previews and the compose modal (`openDraftAttachment`), flagged empty 0-byte attachments (`empty (0 B)`), and surfaced actionable error messages instead of silently falling back to webmail (reserving webmail fallback for providers without direct attachment download).

## [0.6.1] - 2026-11-23

### Changed
- **Thread list sender hierarchy & message counts**:
  - Added `lastSender` to `models.ThreadSummary` (populated from the newest cached message in `ListThreads` and `GetThread`, keeping the Sent view's outgoing recipients intact), so round-trip conversations (`A → B → A`) always identify the latest sender instead of the last first-appearance participant.
  - Formatted multi-message thread rows across the triage window (`quickshell/Common/Senders.js` + `TriageWindow.qml`), the Dux Shell companion (`dms-plugin/DankmailWidget.qml`), and `dmail list` with Gmail-style comma-separated participants: localized `"me"` (`"yo"` / `"eu"`), shortened earlier participants, emphasized latest sender, a compact thread message count badge when `messageCount > 1`, full chronological participant hover tooltips, and row avatars using the latest non-self participant when available.

### Fixed
- **In-place snooze preset chips (`TriageWindow.qml`)**: sized each preset pill from `Math.ceil(implicitWidth) + Theme.spacingS * 2` with `Text.NoWrap` so `In 1 hour`, `This evening`, `Tomorrow`, `This weekend`, and `Next week` no longer truncate inside the row hover overlay.

## [0.6.0] - 2026-11-15

### Added
- **Labels (Gmail accounts)** — see `docs/design/labels.md`:
  - New provider capability `CapLabels` with the optional `provider.LabelManager` (list, create, update, delete, modify, palette) and `provider.LabelPager` interfaces. Only the Gmail provider implements them (over `users.labels.*`, `users.threads.modify` and `users.threads.list(labelIds)`); IMAP and Microsoft do not declare the capability. `ModifyLabels` refuses system label IDs, and deleting a label removes it from every thread without ever deleting mail. The label color palette is the fixed Gmail set, exposed through `labels.palette`.
  - New `Label` ent schema (additive migration) caching each account's label catalog; refreshed at daemon start, after every create/update/delete, on `labels.list {refresh: true}` and after a sync when the cached catalog is older than 10 minutes. Publishes the `labels.changed` bus event.
  - New `label` pending-op type with optimistic update of the thread labels and revert (plus `op.failed`) on permanent failure. A batch that fails is now unwound newest-first, so every op type restores the oldest snapshot.
  - IPC: `labels.list`, `labels.palette`, `labels.create`, `labels.update`, `labels.delete`, `ops.label` (label IDs or names, resolved per account), `threads.fetchLabel`, `accounts.setMonitoredLabels`; `threads.list` gains `labelName`; `accounts.list` reports each account's `capabilities` (`["labels"]` for Gmail).
  - CLI: `dmail label list|create|rename|color|delete|add|remove`.
  - MCP: `list_labels`, `label_threads` (`draft`/`full`), `create_label`, `update_label`, `delete_label` (`full` only); `list_threads` and `search_mail` accept `label` and return `labelNames`.
  - English source strings with `es` and `pt` overrides for the new CLI output.
  - Triage window: label chips on thread rows and in the open thread header; a **Labels** panel with the label tree (merged by name across accounts, nested by `/`) whose views page archived threads on demand; a label picker on `l` for one or several threads (search, toggle, apply, create inline); **Manage labels** in Settings (create, rename, recolor from the Gmail palette or remove the color, delete with confirmation, and an **Always sync** toggle per label). All of it is hidden for accounts without the labels capability.
  - Keyboard shortcut `i` moves the selected archived threads back to the inbox in any non-inbox view.
- **Select all** in the triage list: once a thread is checked, the bulk toolbar offers a select-all button (also `Ctrl+A`) that checks every loaded thread of the current view; pressing it again clears them.

### Changed
- The strip that marks which account a thread or draft row belongs to is twice as wide (6 px).

## [0.5.1] - 2026-11-13

### Fixed
- **Dux Shell companion theme tokens, native tooltips, and manifest clarity**:
  - Replaced the hardcoded hex `accountPalette` and `contrastOnDot` in `dms-plugin/DankmailWidget.qml` with harmonized `Theme.accents` (`container` / `onContainer` pairs with `Theme.primary` / `Theme.onPrimary` fallback) so per-account filter dots follow the active Dux Shell theme in both dark and light modes.
  - Replaced the custom `accountTooltip` `Rectangle` and timer in `dms-plugin/DankmailWidget.qml` with `StateLayer` (`qs.DCommon.Widgets`), using Dux Shell's built-in tooltip host and state/ripple feedback.
  - Replaced remaining literal pixel sizes and margins in `dms-plugin/DankmailWidget.qml` with `Theme.*` tokens and `popoutHeight`-derived layout bounds.
  - Updated `dms-plugin/plugin.json` and `dms-plugin/README.md` to clearly describe the bar badge, per-account filter, and triage popout while noting that the Dux Mail desktop app and `dmail` daemon are installed separately.

## [0.5.0] - 2026-11-13

### Added
- **Renamed to Dux Mail (`dux-mail`) with zero-breakage migration**:
  - Renamed application branding, desktop entry (`org.arqueon.duxmail.desktop`), icons (`duxmail.svg`, `duxmail-tray.svg`), Go module (`github.com/arqueon/dux-mail/core`), repository (`arqueon/dux-mail`), and AUR packages (`dux-mail`, `dux-mail-git`, `dms-shell-plugin-dux-mail` with `provides`/`conflicts`/`replaces` for `dankmail*`).
  - Preserved `dmail` binary, `dmail.service`, and internal DMS widget ID `"dankmailUnread"`, with automatic fallback to existing `~/.config/dankmail`, `~/.local/share/dankmail`, keyring service `dankmail`, and a `dankmail.sock -> duxmail.sock` socket symlink.
- **Native Model Context Protocol server (`dmail mcp`) & headless agent backend**:
  - Added `dmail mcp` (`stdio` JSON-RPC 2.0, protocol `2024-11-05`) exposing 27 tools across accounts, local/remote search, thread & message inspection, silent attachment fetching/saving, triage operations, contacts, drafts, and sending, with `--mode full` (default), `draft`, `draft-strict`, and `readonly` permission profiles.
  - Wrapped untrusted message bodies, snippets, and attachment text previews in `<untrusted_email_content>` / `<untrusted_attachment_content>` tags and ensured zero secret/token exposure over IPC or MCP.
  - Added daemon auto-start in `dmail mcp` and headless mode in `dmail run` (skipping Quickshell `qs` launch when `WAYLAND_DISPLAY` and `DISPLAY` are unset, e.g., over SSH).
  - Added silent `attachments.fetch` IPC (`base64` / cache path + automatic UTF-8 `textPreview` for text/Markdown/CSV/JSON/XML/HTML attachments) alongside interactive `attachments.open` and `attachments.saveAs`.
  - Added server-side full-history `SearchRemote` (`provider.RemoteSearcher`) for **Microsoft Graph** (`$search` KQL with message-to-conversation grouping) and **IMAP** (`UID SEARCH CHARSET UTF-8 TEXT` with `ASCII` fallback and thread grouping), completing parity with Gmail remote search.
- **Rich Markdown & HTML email sending, draft formatting toolbar, and `dmail send` CLI**:
  - Upgraded `core/internal/mailmime` with full Markdown-to-HTML rendering (headings `#..######`, bold, italic, strikethrough `~~`, links, nested bulleted/numbered lists, blockquotes, inline & fenced code blocks, horizontal dividers, and aligned pipe tables) and `SanitizeOutgoingHTML` for custom `htmlBody` payloads (stripping scripts/iframes/forms/event handlers/`javascript:` URLs and auto-distilling a `text/plain` fallback when `body` is omitted).
  - Added `htmlBody` and `format` (`auto` | `markdown` | `html` | `plain`) across `ops.compose`, `ops.reply`, `ops.forward`, `drafts.save`, local `drafts.json` persistence (preserving local Markdown source across Gmail `MergeRemote` syncs), and MCP compose/reply/forward/draft tools.
  - Added `dmail send` CLI (`--account`, `--to`, `--cc`, `--bcc`, `--subject`, `--body`, `--body-file`, `--html`, `--html-file`, `--format`, `--attach`).
  - Upgraded `ComposeModal`, inline quick reply in `TriageWindow`, and the **Drafts** detail pane with a full Markdown formatting toolbar, `Markdown` / `HTML` / `Plain text` mode selector, sanitized rich preview, format badges, and one-click **Send** from saved drafts.
- **Compact filterable account dots in the DMS bar companion**:
  - Replaced the vertical per-account text rows in `dms-plugin/DankmailWidget.qml` with compact `20×20` color-coded filterable dots with unread hover tooltips, matching the desktop triage window.

## [0.4.1] - 2026-11-12

### Fixed
- **Dux Shell 2.0+ `DCommon` widget migration (`#14`)**:
  - Migrated `dms-plugin/DankmailWidget.qml` and `dms-plugin/DankmailSettings.qml` from the deprecated `qs.Widgets` `Dank*` shims (`DankActionButton`, `DankFlickable`, `DankIcon`) to `DActionButton`, `DFlickable`, and `DIcon` from `qs.DCommon.Widgets`.
  - Updated `dms-plugin/plugin.json` (`requires_dms: ">=2.0.0"`) and `dms-plugin/README.md` so DMS 1.x installations are not offered an incompatible companion update.

## [0.4.0] - 2026-11-12

### Added
- **One-click OAuth (`dankcalendar` parity), CLI account setup & account filter tooltips**:
  - Added Step 0 one-click sign-in (`Connect Google Account` / `Connect Microsoft Account`) with PKCE S256 in `AccountAddModal`, reusable OAuth client credential resolution (system keyring + `0600` local fallback + existing accounts + env + `-ldflags -X`), and a native `Import client_secret.json` file picker button.
  - Added `dmail account setup google|microsoft` and `dmail account add google|microsoft|imap` CLI commands, plus hover tooltips (`DankTooltip`) showing each account's email address and unread count on the header account filter dots.
- **Full IMAP + SMTP provider**:
  - Added `core/internal/provider/imap` (`go-imap/v2` + `net/smtp` STARTTLS/TLS, with loopback self-signed TLS tolerance for Proton Mail Bridge) supporting sync, archive/sent pagination, flag/folder triage, replies, compose, and attachments, automatically un-parking previously stored IMAP accounts.
- **OS-native attachment opening & Save as**:
  - Clicking an attachment chip downloads the part on demand into `~/.cache/dankmail/attachments/` (`0600`) and opens it via `xdg-open` (`attachments.open`), with a secondary **Save as…** folder picker button (`attachments.saveAs`) and webmail fallback on error.
- **Snoozed mailbox view, weekend preset & Move to Inbox**:
  - Added a **Snoozed** filter chip ordered by wake time (`SnoozedUntil ASC`), wake-time badges on snoozed threads, **Unsnooze** actions (`ops.unsnooze`), and a **This weekend** (Saturday 09:00) snooze preset, wrapping inline row snooze presets within the thread column margins so options never clip at the window edge.
  - Added **Move to Inbox** (`ops.unarchive`) across the preview toolbar, thread row hover actions, bulk selection bar, and the `dankmailUnread` bar popout for archived and other non-inbox threads, flushing pending undoable actions immediately on filter switches or window close.
- **HTML-to-Markdown message distillation & full body resync**:
  - Added `core/internal/mailtext` (`html-to-markdown/v2`) across Gmail, Microsoft Graph, and IMAP so HTML messages retain readable link labels, headings, lists, and multi-column data tables while unwrapping layout tables, sanitizing `<img>` / linked-banner nodes, and stripping hidden preheaders and tracking pixels, plus a per-account full resync button in `SettingsModal`.
  - Replaced regex-only Markdown link/image parsing in `BodyFormatter.js` with balanced token scanners so cached and incoming links/images with optional titles, parentheses or spaces in URLs, multi-line block wrappers, and `data:` URIs never leak raw `!` or `(...)` syntax.
- **Selectable & copyable `Subject`**:
  - Replaced static subject labels in thread and draft previews with read-only mouse-selectable `TextEdit` controls and one-click clipboard copy buttons.

### Fixed
- **Dux Shell (`dms-theme-sync`) theme roles, typography, and WCAG contrast**:
  - Updated `Theme.qml` to watch `~/.cache/dms/dms-colors.json` and `~/.cache/dms/dms-typography.json` (with `~/.cache/DankMaterialShell/` fallback), honor `"mode": "dark"|"light"`, load full Material 3 `on_*` / `secondary_container` / `tertiary_container` / `inverse_surface` roles, and enforce WCAG contrast safeguards.
  - Replaced all 30 `primaryContainer`+`primary` low-contrast buttons/chips across `quickshell/` and `dms-plugin/` with `Theme.primary`+`Theme.primaryText` (filled actions) or `Theme.primaryContainer`+`Theme.onPrimaryContainer` (tonal chips), and removed hardcoded hex colors in `TriageWindow.qml`.

## [0.3.12] - 2026-10-15

### Added
- **Drafts section & draft editing**:
  - Added a **Drafts** view in both the main `TriageWindow` filter bar and the `dankmailUnread` DankMaterialShell bar popout.
  - Added local draft persistence (`drafts.json`) synchronized with Gmail `users.drafts` (`ListDrafts`, `GetDraft`, `CreateDraft`, `UpdateDraft`, `DeleteDraft`) over IPC (`drafts.list`, `drafts.save`, `drafts.delete`, `ui.editDraft`).
  - Clicking a draft in the bar popout or clicking **Edit draft** in the triage window opens `ComposeModal` pre-populated with its recipients (`To`, `Cc`, `Bcc`), subject, body, and attachments.
- **Rich composer, URL links, `Cc`/`Bcc`, and file attachments**:
  - Added `Cc / Bcc` recipient fields with contact autocomplete, a formatting and URL link insertion toolbar (`**bold**`, `*italic*`, `[label](url)`, bulleted/numbered lists, quotes, code, horizontal rules), and a live rich-text **Preview** toggle in `ComposeModal`.
  - Added a native DankMail-styled multi-file attachment picker (`FilePickerModal.qml` backed by `fs.list` IPC) in both `ComposeModal` and inline quick reply, avoiding unstyled `QtQuick.Dialogs` fallbacks under `QT_QUICK_CONTROLS_STYLE=Material`.
  - Updated `mailmime` to build `multipart/mixed` base64 attachments and `multipart/alternative` (`text/plain` + `text/html`) when messages contain Markdown links or formatting.
- **Thread message selector & copyable sender/recipient addresses**:
  - Added a horizontal message selector bar in the preview pane for multi-message threads so any message in a conversation can be inspected directly.
  - Added RFC 2047 MIME word decoding (`=?utf-8?q?...?=`, `=?utf-8?b?...?=`) and interactive address chips for sender (`From`) and recipients (`To`, `Cc`) with one-click clipboard copy and a **Copy all emails** action.

### Fixed
- **Reader formatting & link activation**:
  - Unwrapped Gmail redirect URLs (`https://www.google.com/url?q=...`), merged soft-wrapped `label <https://...>` plain-text links, linkified bare domains (such as `plataformas.udgplus.udg.mx`) and `<email@domain>` addresses, and improved multi-line `*...*` emphasis and nested list parsing in `BodyFormatter.js`.
  - Fixed link hover cursor detection and click handling on `TextEdit` (`selectByMouse: true`) using `TapHandler` + `linkAt` and daemon-side `ui.openUrl` (`xdg-open`).
  - Fixed chip width calculations (`Layout.preferredWidth` / `contentWidth` with `Text.NoWrap`) in `RowLayout` headers and suppressed false-positive BCC warnings on forwarded mail when recipients are present.

## [0.3.11] - 2026-10-02

### Added
- Resumable mailbox sync checkpoints across quota pauses and restarts.
- **Sent** mailbox filter with on-demand pagination (`threads.fetchSent`) for Gmail and Microsoft Graph.
- **Not spam** rescue action (`ops.unspam`) for single threads and cross-account bulk selections.

### Fixed
- Companion socket reconnection recovery and translation installation in `dms-plugin`.

## [0.3.10] - 2026-09-30

### Fixed
- Paginated Gmail archive history (`threads.fetchArchived`) so **Archived** loads unstarred archived conversations beyond the local cache.

## [0.3.9] - 2026-09-29

### Added
- **Archived** quick filter in the triage window.
