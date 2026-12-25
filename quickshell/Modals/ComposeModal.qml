import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/AttachInput.js" as AttachInput
import "../Common/BodyFormatter.js" as BodyFormatter
import "../Common/Recipients.js" as Recipients

// Full composer and draft editor: sender-account selector, To/Cc/Bcc with
// keyboard-navigable contact autocomplete, Subject, formatting + link
// insertion toolbar (Markdown & HTML), segmented format selector with
// assisted conversion, Edit/Split/Preview views, syntax highlighting,
// file attachments, draft saving/editing, and threaded reply sending.
FloatingWindow {
    id: modal

    title: draftId !== "" ? I18n.tr("Edit draft", "compose") : I18n.tr("New message", "compose")
    implicitWidth: 740
    implicitHeight: 680
    minimumSize: Qt.size(600, 520)
    color: Theme.surface
    visible: false

    property string draftId: ""
    property string providerMessageId: ""
    property int threadId: 0
    property string providerThreadId: ""
    property string inReplyTo: ""
    property string accountId: ""
    property var recipients: []
    property var ccRecipients: []
    property var bccRecipients: []
    property bool showCcBcc: false
    property string activeRecipientField: "to"
    property var suggestions: []
    property int suggestionIndex: -1
    property var attachments: []
    property string formatMode: "markdown" // "markdown" | "html" | "plain"
    property string viewMode: "edit" // "edit" | "split" | "preview"
    property bool showLinkBar: false
    property bool confirmDiscard: false
    property bool sending: false
    property bool savingDraft: false
    property string error: ""
    property string statusNotice: ""

    // Assisted format conversion undo state.
    property bool conversionBannerVisible: false
    property string conversionFrom: ""
    property string conversionTo: ""
    property string conversionPrevText: ""

    // Autosave: edits mark the message dirty; it is saved as a draft 3 s
    // after typing stops, and when the window closes or is reused for
    // another message. Sending or discarding clears it, so nothing is saved
    // after that. _session tells a late save reply which message it was for.
    property bool dirty: false
    property bool _loading: false
    property bool _discarded: false
    property int _session: 0

    readonly property bool isReplyContext: threadId > 0 || providerThreadId !== "" || inReplyTo !== ""
    readonly property string activeViewMode: formatMode === "plain" ? "edit" : viewMode

    function markDirty() {
        if (_loading || !visible || sending)
            return;
        dirty = true;
        autosaveTimer.restart();
    }

    function hasContent() {
        return recipients.length > 0 || ccRecipients.length > 0 || bccRecipients.length > 0 || subjectField.text.trim() !== "" || bodyInput.text.trim() !== "" || attachments.length > 0;
    }

    function flushAutosave() {
        autosaveTimer.stop();
        if (!dirty || sending || _discarded)
            return;
        if (savingDraft) {
            if (hasContent()) {
                const next = Object.assign({}, _exitParams);
                next[_session] = draftParams();
                _exitParams = next;
            }
            return;
        }
        saveDraft(false, true);
    }

    property var _exitParams: ({})

    Timer {
        id: autosaveTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (modal.dirty)
                modal.saveDraft(false, true);
        }
    }

    onVisibleChanged: {
        if (!visible)
            flushAutosave();
        else
            SyntaxService.ensureProbed();
    }
    onRecipientsChanged: markDirty()
    onCcRecipientsChanged: markDirty()
    onBccRecipientsChanged: markDirty()
    onAttachmentsChanged: markDirty()
    onFormatModeChanged: {
        markDirty();
        if (formatMode === "plain")
            viewMode = "edit";
    }
    onViewModeChanged: {
        if (viewMode === "split" && width < 920)
            implicitWidth = 960;
    }
    onAccountIdChanged: markDirty()

    Connections {
        target: subjectField
        function onTextChanged() {
            modal.markDirty();
        }
    }

    Connections {
        target: bodyInput
        function onTextChanged() {
            modal.markDirty();
        }
    }

    function resetFields() {
        flushAutosave();
        _loading = true;
        _session++;
        dirty = false;
        _discarded = false;
        confirmDiscard = false;
        conversionBannerVisible = false;
        conversionFrom = "";
        conversionTo = "";
        conversionPrevText = "";
        draftId = "";
        providerMessageId = "";
        threadId = 0;
        providerThreadId = "";
        inReplyTo = "";
        accountId = DankMailService.accounts.length > 0 ? DankMailService.accounts[0].id : "";
        recipients = [];
        ccRecipients = [];
        bccRecipients = [];
        showCcBcc = false;
        activeRecipientField = "to";
        suggestions = [];
        suggestionIndex = -1;
        attachments = [];
        formatMode = "markdown";
        viewMode = "edit";
        showLinkBar = false;
        sending = false;
        savingDraft = false;
        error = "";
        statusNotice = "";
        toInput.text = "";
        ccInput.text = "";
        bccInput.text = "";
        subjectField.text = "";
        bodyInput.text = "";
        linkLabelInput.text = "";
        linkUrlInput.text = "";
        _loading = false;
    }

    function show() {
        resetFields();
        visible = true;
        toInput.forceActiveFocus();
    }

    function _uniqueNormalized(items) {
        const out = [];
        const seen = {};
        const list = Array.isArray(items) ? items : [];
        for (let i = 0; i < list.length; i++) {
            const email = normalizeAddressToken(list[i]);
            if (!email || !Recipients.isValidEmail(email))
                continue;
            const key = email.toLowerCase();
            if (seen[key])
                continue;
            seen[key] = true;
            out.push(email);
        }
        return out;
    }

    function showPrefilled(p) {
        resetFields();
        _loading = true;
        if (p) {
            if (p.accountId && String(p.accountId) !== "")
                accountId = String(p.accountId);
            if (p.threadId && Number(p.threadId) > 0)
                threadId = Number(p.threadId);
            if (p.providerThreadId)
                providerThreadId = String(p.providerThreadId);
            if (p.inReplyTo)
                inReplyTo = String(p.inReplyTo);
            recipients = _uniqueNormalized(p.to);
            ccRecipients = _uniqueNormalized(p.cc);
            bccRecipients = _uniqueNormalized(p.bcc);
            showCcBcc = ccRecipients.length > 0 || bccRecipients.length > 0;
            if (Array.isArray(p.attachments) && p.attachments.length > 0) {
                attachments = p.attachments.map(a => ({
                    "messageId": a.messageId || "",
                    "attachmentId": a.attachmentId || "",
                    "filename": a.filename || "",
                    "mimeType": a.mimeType || "",
                    "size": a.size || 0,
                    "path": a.path || ""
                }));
            }
            if (p.format === "html" || p.format === "plain" || p.format === "markdown")
                formatMode = p.format;
            if (p.subject !== undefined && p.subject !== null)
                subjectField.text = String(p.subject);
            if (p.body !== undefined && p.body !== null)
                bodyInput.text = String(p.body);
        }
        _loading = false;
        visible = true;
        if (recipients.length === 0)
            toInput.forceActiveFocus();
        else if (subjectField.text.trim() === "")
            subjectField.forceActiveFocus();
        else
            bodyInput.forceActiveFocus();
    }

    function editDraft(d) {
        if (!d)
            return;
        resetFields();
        _loading = true;
        draftId = d.id || "";
        providerMessageId = d.providerMessageId || "";
        threadId = d.threadId || 0;
        providerThreadId = d.providerThreadId || "";
        inReplyTo = d.inReplyTo || "";
        accountId = d.accountId || (DankMailService.accounts.length > 0 ? DankMailService.accounts[0].id : "");
        recipients = (d.to || []).slice();
        ccRecipients = (d.cc || []).slice();
        bccRecipients = (d.bcc || []).slice();
        showCcBcc = ccRecipients.length > 0 || bccRecipients.length > 0;
        attachments = (d.attachments || []).map(a => ({
            "messageId": a.messageId || "",
            "attachmentId": a.attachmentId || "",
            "filename": a.filename || "",
            "mimeType": a.mimeType || "",
            "size": a.size || 0,
            "path": a.path || ""
        }));
        if (d.format === "plain") {
            formatMode = "plain";
            bodyInput.text = d.body || "";
        } else if (d.format === "html" || (d.htmlBody && d.htmlBody !== "" && (!d.body || d.body === ""))) {
            formatMode = "html";
            bodyInput.text = d.htmlBody || d.body || "";
        } else {
            formatMode = "markdown";
            bodyInput.text = d.body || "";
        }
        subjectField.text = d.subject || "";
        _loading = false;
        visible = true;
        bodyInput.forceActiveFocus();
    }

    function normalizeAddressToken(raw) {
        const parsed = DankMailService.parseAddress(raw);
        return parsed.email !== "" ? parsed.email : Recipients.extractEmail(raw);
    }

    function addRecipientTo(field, rawText) {
        const parsed = Recipients.parseRecipientList(rawText);
        let list = field === "cc" ? ccRecipients.slice() : field === "bcc" ? bccRecipients.slice() : recipients.slice();
        for (let i = 0; i < parsed.valid.length; i++) {
            const email = parsed.valid[i];
            if (!list.some(r => r.toLowerCase() === email.toLowerCase()))
                list.push(email);
        }
        const remaining = parsed.invalid.join(", ");
        if (field === "cc") {
            ccRecipients = list;
            ccInput.text = remaining;
        } else if (field === "bcc") {
            bccRecipients = list;
            bccInput.text = remaining;
        } else {
            recipients = list;
            toInput.text = remaining;
        }
        if (parsed.invalid.length > 0)
            error = I18n.tr("Invalid recipient address: %1", "compose").arg(parsed.invalid[0]);
        else if (error.startsWith(I18n.tr("Invalid recipient address: %1", "compose").split("%1")[0]))
            error = "";
        suggestions = [];
        suggestionIndex = -1;
        return parsed.invalid.length === 0;
    }

    function addRecipient(email) {
        addRecipientTo(activeRecipientField, email);
    }

    function removeRecipientFrom(field, email) {
        if (field === "cc")
            ccRecipients = ccRecipients.filter(r => r !== email);
        else if (field === "bcc")
            bccRecipients = bccRecipients.filter(r => r !== email);
        else
            recipients = recipients.filter(r => r !== email);
    }

    function handleRecipientKey(field, fieldItem, event) {
        if (suggestions.length > 0) {
            if (event.key === Qt.Key_Down) {
                suggestionIndex = (suggestionIndex + 1) % suggestions.length;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Up) {
                suggestionIndex = suggestionIndex <= 0 ? (suggestions.length - 1) : (suggestionIndex - 1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Escape) {
                suggestions = [];
                suggestionIndex = -1;
                event.accepted = true;
                return;
            }
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) && suggestionIndex >= 0 && suggestionIndex < suggestions.length) {
                addRecipientTo(field, suggestions[suggestionIndex].email);
                event.accepted = true;
                return;
            }
        }
        if (event.key === Qt.Key_Backspace && fieldItem.text === "") {
            const list = field === "cc" ? ccRecipients : field === "bcc" ? bccRecipients : recipients;
            if (list.length > 0) {
                const next = list.slice(0, list.length - 1);
                if (field === "cc")
                    ccRecipients = next;
                else if (field === "bcc")
                    bccRecipients = next;
                else
                    recipients = next;
                event.accepted = true;
            }
        }
    }

    function flushTypedRecipients() {
        let ok = true;
        if (toInput.text.trim() !== "")
            ok = addRecipientTo("to", toInput.text) && ok;
        if (ccInput.text.trim() !== "")
            ok = addRecipientTo("cc", ccInput.text) && ok;
        if (bccInput.text.trim() !== "")
            ok = addRecipientTo("bcc", bccInput.text) && ok;
        return ok;
    }

    function addAttachmentFiles(fileUrls) {
        const list = attachments.slice();
        for (let i = 0; i < fileUrls.length; i++) {
            let p = String(fileUrls[i] || "").trim();
            if (p.startsWith("file://")) {
                try {
                    p = decodeURIComponent(p.substring(7));
                } catch (e) {
                    p = p.substring(7);
                }
            }
            if (p === "")
                continue;
            const slash = p.lastIndexOf("/");
            const name = slash >= 0 ? p.substring(slash + 1) : p;
            if (!list.some(a => a.path === p && a.filename === name)) {
                list.push({
                    "filename": name,
                    "path": p,
                    "size": 0,
                    "mimeType": ""
                });
            }
        }
        attachments = list;
    }

    function pickAttachments() {
        DankMailService.pickFiles(I18n.tr("Attach files", "compose"), true, paths => modal.addAttachmentFiles(paths), () => filePicker.open());
    }

    function pasteIntoBody(event) {
        if (!AttachInput.pasteWantsAttach(Quickshell.clipboardText))
            return;
        event.accepted = true;
        DankMailService.clipboardAttachments(paths => {
            if (paths.length > 0)
                modal.addAttachmentFiles(paths);
            else
                bodyInput.paste();
        });
    }

    function noteSkippedLinks(count) {
        modal.error = I18n.tr("Web links are not attached: %1", "compose").arg(count);
    }

    function removeAttachment(idx) {
        const list = attachments.slice();
        list.splice(idx, 1);
        attachments = list;
    }

    function formatSize(bytes) {
        if (!bytes || bytes <= 0)
            return "";
        if (bytes < 1024)
            return bytes + " B";
        if (bytes < 1024 * 1024)
            return (bytes / 1024).toFixed(0) + " KB";
        return (bytes / (1024 * 1024)).toFixed(1) + " MB";
    }

    // Undo-safe range replacement: uses TextEdit.remove + insert instead of
    // reassigning .text so Ctrl+Z / Ctrl+Shift+Z work across formatting edits.
    function replaceRange(start, end, replacement, selectStartOffset, selectEndOffset) {
        if (end > start)
            bodyInput.remove(start, end);
        bodyInput.insert(start, replacement);
        if (selectStartOffset !== undefined && selectEndOffset !== undefined)
            bodyInput.select(start + selectStartOffset, start + selectEndOffset);
        else
            bodyInput.cursorPosition = start + replacement.length;
        bodyInput.forceActiveFocus();
    }

    function wrapSelection(prefix, suffix, placeholder) {
        const start = bodyInput.selectionStart;
        const end = bodyInput.selectionEnd;
        const hasSel = start !== end;
        const selected = hasSel ? bodyInput.text.substring(start, end) : placeholder;
        const replacement = prefix + selected + suffix;
        if (hasSel)
            replaceRange(start, end, replacement);
        else
            replaceRange(start, end, replacement, prefix.length, prefix.length + selected.length);
    }

    function insertLinePrefix(prefix, numbered) {
        const start = bodyInput.selectionStart;
        const end = bodyInput.selectionEnd;
        const full = bodyInput.text;
        const blockStart = full.lastIndexOf("\n", Math.max(0, start - 1)) + 1;
        let blockEnd = full.indexOf("\n", Math.max(start, end));
        if (blockEnd === -1)
            blockEnd = full.length;
        const lines = full.substring(blockStart, blockEnd).split("\n");
        const nextLines = [];
        for (let i = 0; i < lines.length; i++) {
            const p = numbered ? `${i + 1}. ` : prefix;
            nextLines.push(p + lines[i]);
        }
        replaceRange(blockStart, blockEnd, nextLines.join("\n"));
    }

    function insertHtmlList(ordered) {
        const start = bodyInput.selectionStart;
        const end = bodyInput.selectionEnd;
        const tag = ordered ? "ol" : "ul";
        const selected = start !== end ? bodyInput.text.substring(start, end) : I18n.tr("Item", "compose");
        const items = selected.split("\n").map(l => `  <li>${l.trim()}</li>`).join("\n");
        const lead = (start > 0 && bodyInput.text[start - 1] !== "\n") ? "\n" : "";
        replaceRange(start, end, `${lead}<${tag}>\n${items}\n</${tag}>\n`);
    }

    function cycleHeading() {
        const pos = bodyInput.cursorPosition;
        const full = bodyInput.text;
        const lineStart = full.lastIndexOf("\n", Math.max(0, pos - 1)) + 1;
        let lineEnd = full.indexOf("\n", lineStart);
        if (lineEnd === -1)
            lineEnd = full.length;
        const line = full.substring(lineStart, lineEnd);
        let nextLine = line;
        if (line.startsWith("### "))
            nextLine = line.substring(4);
        else if (line.startsWith("## "))
            nextLine = "### " + line.substring(3);
        else if (line.startsWith("# "))
            nextLine = "## " + line.substring(2);
        else
            nextLine = "# " + line;
        replaceRange(lineStart, lineEnd, nextLine);
    }

    function insertCodeBlock() {
        const start = bodyInput.selectionStart;
        const end = bodyInput.selectionEnd;
        const full = bodyInput.text;
        const selected = start !== end ? full.substring(start, end) : "code";
        const lead = (start > 0 && full[start - 1] !== "\n") ? "\n" : "";
        const replacement = formatMode === "html"
            ? `${lead}<pre><code>${BodyFormatter.escapeHtml(selected)}</code></pre>\n`
            : `${lead}\`\`\`\n${selected}\n\`\`\`\n`;
        replaceRange(start, end, replacement);
    }

    function insertTableTemplate() {
        const start = bodyInput.selectionStart;
        const end = bodyInput.selectionEnd;
        const full = bodyInput.text;
        const lead = (start > 0 && full[start - 1] !== "\n") ? "\n\n" : "";
        const tpl = formatMode === "html"
            ? `${lead}<table>\n  <thead><tr><th>Column 1</th><th>Column 2</th></tr></thead>\n  <tbody><tr><td>Value 1</td><td>Value 2</td></tr></tbody>\n</table>\n`
            : `${lead}| Column 1 | Column 2 |\n| --- | --- |\n| Value 1 | Value 2 |\n`;
        replaceRange(start, end, tpl);
    }

    function formatDisplayName(mode) {
        if (mode === "html")
            return I18n.tr("HTML", "compose");
        if (mode === "plain")
            return I18n.tr("Plain text", "compose");
        return I18n.tr("Markdown", "compose");
    }

    function switchFormatMode(nextMode) {
        if (nextMode === formatMode)
            return;
        const prevMode = formatMode;
        const raw = bodyInput.text;
        conversionBannerVisible = false;
        formatMode = nextMode;
        if (raw.trim() === "")
            return;
        DankMailService.convertFormat(prevMode, nextMode, raw, resp => {
            if (!resp || resp.error || !resp.result || resp.result.content === undefined)
                return;
            const converted = String(resp.result.content);
            if (converted === raw)
                return;
            modal.conversionFrom = prevMode;
            modal.conversionTo = nextMode;
            modal.conversionPrevText = raw;
            modal.replaceRange(0, bodyInput.text.length, converted);
            modal.conversionBannerVisible = true;
        });
    }

    function keepRawBeforeConversion() {
        if (!conversionBannerVisible)
            return;
        replaceRange(0, bodyInput.text.length, conversionPrevText);
        conversionBannerVisible = false;
    }

    function undoFormatConversion() {
        if (!conversionBannerVisible)
            return;
        formatMode = conversionFrom;
        replaceRange(0, bodyInput.text.length, conversionPrevText);
        conversionBannerVisible = false;
    }

    function openLinkBar() {
        showLinkBar = !showLinkBar;
        if (showLinkBar) {
            const start = bodyInput.selectionStart;
            const end = bodyInput.selectionEnd;
            if (start !== end)
                linkLabelInput.text = bodyInput.text.substring(start, end);
            linkUrlInput.forceActiveFocus();
        }
    }

    function insertMarkdownLink() {
        let url = linkUrlInput.text.trim();
        if (url === "")
            return;
        if (!/^(https?:\/\/|mailto:)/i.test(url)) {
            if (url.indexOf("@") !== -1 && url.indexOf("/") === -1)
                url = "mailto:" + url;
            else
                url = "https://" + url;
        }
        const label = linkLabelInput.text.trim() !== "" ? linkLabelInput.text.trim() : url;
        const snippet = formatMode === "html"
            ? `<a href="${BodyFormatter.escapeHtml(url)}">${BodyFormatter.escapeHtml(label)}</a>`
            : `[${label}](${url})`;
        replaceRange(bodyInput.selectionStart, bodyInput.selectionEnd, snippet);
        linkLabelInput.text = "";
        linkUrlInput.text = "";
        showLinkBar = false;
    }

    function openEditorContextMenu(mx, my) {
        const hasSel = bodyInput.selectedText !== "";
        const items = [];
        if (hasSel) {
            items.push({
                "label": I18n.tr("Cut", "context menu"),
                "icon": "content_cut",
                "shortcut": "Ctrl+X",
                "action": () => {
                    DankMailService.copyText(bodyInput.selectedText);
                    bodyInput.remove(bodyInput.selectionStart, bodyInput.selectionEnd);
                }
            });
            items.push({
                "label": I18n.tr("Copy", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => DankMailService.copyText(bodyInput.selectedText)
            });
        }
        items.push({
            "label": I18n.tr("Paste", "context menu"),
            "icon": "content_paste",
            "shortcut": "Ctrl+V",
            "action": () => {
                if (AttachInput.pasteWantsAttach(Quickshell.clipboardText)) {
                    DankMailService.clipboardAttachments(paths => {
                        if (paths.length > 0)
                            modal.addAttachmentFiles(paths);
                        else
                            bodyInput.paste();
                    });
                } else {
                    bodyInput.paste();
                }
            }
        });
        items.push({ "separator": true });
        items.push({
            "label": I18n.tr("Select all", "context menu"),
            "icon": "select_all",
            "shortcut": "Ctrl+A",
            "action": () => {
                bodyInput.forceActiveFocus();
                bodyInput.selectAll();
            }
        });
        previewContextMenu.openAt(bodyInput, mx, my, items);
    }

    function openPreviewContextMenu(mx, my) {
        const rawLink = bodyPreview.linkAt(mx, my) || "";
        const link = rawLink !== "" ? (BodyFormatter.unwrapUrl ? BodyFormatter.unwrapUrl(rawLink) : rawLink) : "";
        const sel = BodyFormatter.stripSoftBreaks(bodyPreview.selectedText);
        const items = [];
        if (link !== "" && BodyFormatter.safeUrl(link)) {
            items.push({
                "label": I18n.tr("Open link", "context menu"),
                "icon": "open_in_new",
                "action": () => DankMailService.openExternalUrl(link)
            });
            items.push({
                "label": I18n.tr("Copy link", "context menu"),
                "icon": "link",
                "sublabel": link,
                "action": () => {
                    DankMailService.copyText(link);
                    modal.statusNotice = I18n.tr("Link copied", "context menu");
                }
            });
            items.push({ "separator": true });
        }
        if (sel !== "") {
            items.push({
                "label": I18n.tr("Copy", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => {
                    DankMailService.copyText(sel);
                    modal.statusNotice = I18n.tr("Copied selection", "attachment preview");
                }
            });
        }
        items.push({
            "label": I18n.tr("Select all", "context menu"),
            "icon": "select_all",
            "shortcut": "Ctrl+A",
            "action": () => {
                bodyPreview.forceActiveFocus();
                bodyPreview.selectAll();
            }
        });
        items.push({
            "label": I18n.tr("Copy all text", "context menu"),
            "icon": "content_copy",
            "action": () => {
                DankMailService.copyText(bodyInput.text);
                modal.statusNotice = I18n.tr("Copied all text", "attachment preview");
            }
        });
        previewContextMenu.openAt(bodyPreview, mx, my, items);
    }

    function saveDraft(closeAfter, auto) {
        if (!auto)
            flushTypedRecipients();
        if (accountId === "" || sending)
            return;
        if (savingDraft) {
            if (!auto)
                dirty = true;
            return;
        }
        if (!hasContent()) {
            dirty = false;
            return;
        }
        autosaveTimer.stop();
        savingDraft = true;
        dirty = false;
        error = "";
        if (!auto)
            statusNotice = "";
        const session = _session;
        DankMailService.saveDraft(draftParams(), resp => {
            if (session !== modal._session) {
                const pending = modal._exitParams[session];
                if (pending) {
                    const rest = Object.assign({}, modal._exitParams);
                    delete rest[session];
                    modal._exitParams = rest;
                }
                if (!resp.error && resp.result && resp.result.id && modal._discardedSessions.indexOf(session) !== -1) {
                    DankMailService.deleteDraft(resp.result.id, null);
                } else if (pending) {
                    if (!resp.error && resp.result && resp.result.id)
                        pending.id = resp.result.id;
                    DankMailService.saveDraft(pending, null);
                }
                return;
            }
            modal.savingDraft = false;
            if (resp.error) {
                modal.error = resp.error;
                modal.dirty = true;
                return;
            }
            if (modal._discarded) {
                if (resp.result && resp.result.id)
                    DankMailService.deleteDraft(resp.result.id, null);
                return;
            }
            modal._loading = true;
            if (resp.result && resp.result.id)
                modal.draftId = resp.result.id;
            if (resp.result && resp.result.providerMessageId)
                modal.providerMessageId = resp.result.providerMessageId;
            if (resp.result && resp.result.attachments)
                modal.attachments = resp.result.attachments;
            modal._loading = false;
            modal.statusNotice = auto ? I18n.tr("Saved automatically", "compose") : I18n.tr("Draft saved", "compose");
            if (closeAfter)
                modal.visible = false;
            if (modal.dirty) {
                if (modal.visible)
                    autosaveTimer.restart();
                else
                    modal.saveDraft(false, true);
            }
        });
    }

    function draftParams() {
        const isHtml = formatMode === "html";
        return {
            "id": draftId,
            "account": accountId,
            "threadId": threadId,
            "providerThreadId": providerThreadId,
            "inReplyTo": inReplyTo,
            "to": recipients,
            "cc": ccRecipients,
            "bcc": bccRecipients,
            "subject": subjectField.text,
            "body": isHtml ? "" : bodyInput.text,
            "htmlBody": isHtml ? bodyInput.text : "",
            "format": formatMode === "plain" ? "plain" : (isHtml ? "html" : "markdown"),
            "attachments": attachments
        };
    }

    property var _discardedSessions: []

    function discardDraft() {
        autosaveTimer.stop();
        dirty = false;
        confirmDiscard = false;
        _discarded = true;
        _discardedSessions = _discardedSessions.concat([_session]);
        if (draftId !== "") {
            const idToRemove = draftId;
            DankMailService.deleteDraft(idToRemove, () => {
                modal.visible = false;
            });
        } else {
            modal.visible = false;
        }
    }

    function send() {
        if (!flushTypedRecipients())
            return;
        const totalRcpts = recipients.length + ccRecipients.length + bccRecipients.length;
        if (totalRcpts === 0 || (bodyInput.text.trim() === "" && attachments.length === 0) || sending || accountId === "")
            return;
        autosaveTimer.stop();
        sending = true;
        error = "";
        statusNotice = "";
        const isHtml = formatMode === "html";
        DankMailService.compose(accountId, recipients, subjectField.text, isHtml ? "" : bodyInput.text, resp => {
            modal.sending = false;
            if (resp.error) {
                modal.error = resp.error;
                return;
            }
            modal.dirty = false;
            modal._discarded = true;
            modal._discardedSessions = modal._discardedSessions.concat([modal._session]);
            modal.visible = false;
        }, {
            "cc": ccRecipients,
            "bcc": bccRecipients,
            "attachments": attachments,
            "draftId": draftId,
            "threadId": threadId,
            "providerThreadId": providerThreadId,
            "inReplyTo": inReplyTo,
            "htmlBody": isHtml ? bodyInput.text : "",
            "format": formatMode === "plain" ? "plain" : (isHtml ? "html" : "markdown")
        });
    }

    FilePickerModal {
        id: filePicker
        onFilesSelected: paths => modal.addAttachmentFiles(paths)
    }

    DankContextMenu {
        id: previewContextMenu
    }

    Loader {
        id: bodyHighlighterLoader
        active: modal.visible && SyntaxService.available && modal.formatMode !== "plain"
        source: active ? "../Modules/PreviewHighlighter.qml" : ""
        onLoaded: {
            item.textDocument = Qt.binding(() => bodyInput);
            item.fileName = Qt.binding(() => modal.formatMode === "html" ? "draft.html" : "draft.md");
            item.lightMode = Qt.binding(() => Theme.isLightMode);
        }
    }

    Shortcut {
        sequence: "Ctrl+S"
        enabled: modal.visible
        onActivated: modal.saveDraft(false)
    }

    Shortcut {
        sequence: "Ctrl+B"
        enabled: modal.visible && bodyInput.activeFocus && modal.formatMode !== "plain"
        onActivated: modal.formatMode === "html"
            ? modal.wrapSelection("<strong>", "</strong>", I18n.tr("bold", "compose"))
            : modal.wrapSelection("**", "**", I18n.tr("bold", "compose"))
    }

    Shortcut {
        sequence: "Ctrl+I"
        enabled: modal.visible && bodyInput.activeFocus && modal.formatMode !== "plain"
        onActivated: modal.formatMode === "html"
            ? modal.wrapSelection("<em>", "</em>", I18n.tr("italic", "compose"))
            : modal.wrapSelection("*", "*", I18n.tr("italic", "compose"))
    }

    Shortcut {
        sequence: "Ctrl+K"
        enabled: modal.visible && bodyInput.activeFocus && modal.formatMode !== "plain"
        onActivated: modal.openLinkBar()
    }

    Shortcut {
        sequence: "Escape"
        enabled: modal.visible
        onActivated: {
            if (modal.showLinkBar) {
                modal.showLinkBar = false;
                bodyInput.forceActiveFocus();
            } else if (modal.suggestions.length > 0) {
                modal.suggestions = [];
                modal.suggestionIndex = -1;
            } else if (modal.confirmDiscard) {
                modal.confirmDiscard = false;
            } else {
                modal.visible = false;
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.spacingXL
        spacing: Theme.spacingS

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingM

            DankIcon {
                name: modal.draftId !== "" ? "edit_note" : "edit_square"
                size: Theme.iconSize
                color: Theme.primary
            }

            StyledText {
                text: modal.draftId !== "" ? I18n.tr("Edit draft", "compose") : I18n.tr("New message", "compose")
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.DemiBold
            }

            StyledRect {
                visible: modal.isReplyContext
                implicitWidth: replyCtxRow.implicitWidth + Theme.spacingM * 2
                implicitHeight: 24
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 24
                radius: 12
                color: Theme.secondaryContainer

                RowLayout {
                    id: replyCtxRow
                    anchors.centerIn: parent
                    spacing: Theme.spacingXS

                    DankIcon {
                        name: "reply"
                        size: 13
                        color: Theme.onSecondaryContainer
                    }

                    StyledText {
                        text: I18n.tr("Replying in thread", "compose")
                        font.pixelSize: Theme.fontSizeSmall - 1
                        color: Theme.onSecondaryContainer
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                visible: modal.statusNotice !== ""
                text: modal.statusNotice
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.primary
            }

            DankActionButton {
                id: closeComposeBtn
                iconName: "close"
                onEntered: composeTooltip.show(closeComposeBtn, I18n.tr("Close (saves draft)", "compose"), "bottom")
                onExited: composeTooltip.hide(closeComposeBtn)
                onClicked: modal.visible = false
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Theme.outlineMedium
        }

        // Sender account.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacingS
            visible: DankMailService.accounts.length > 1

            Repeater {
                model: DankMailService.accounts

                delegate: StyledRect {
                    id: acctChip
                    required property var modelData
                    readonly property bool active: modal.accountId === modelData.id

                    width: acctRow.implicitWidth + Theme.spacingL
                    height: 30
                    radius: 15
                    color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                    RowLayout {
                        id: acctRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: DankMailService.accountColor(acctChip.modelData.id)
                        }

                        StyledText {
                            text: acctChip.modelData.email
                            font.pixelSize: Theme.fontSizeSmall
                            color: acctChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                        }
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        onClicked: modal.accountId = acctChip.modelData.id
                    }
                }
            }
        }

        // To recipients chips.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacingXS
            visible: modal.recipients.length > 0

            Repeater {
                model: modal.recipients

                delegate: StyledRect {
                    id: rcptChip
                    required property string modelData
                    width: rcptRow.implicitWidth + Theme.spacingL
                    height: 28
                    radius: 14
                    color: Theme.surfaceContainerHighest

                    RowLayout {
                        id: rcptRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        StyledText {
                            text: rcptChip.modelData
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        DankIcon {
                            name: "close"
                            size: 14
                            color: Theme.surfaceTextMedium

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: modal.removeRecipientFrom("to", rcptChip.modelData)
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingS

            DankTextField {
                id: toInput
                Layout.fillWidth: true
                iconName: "person"
                placeholderText: I18n.tr("To — type a name or address", "compose")
                onTextChanged: {
                    modal.activeRecipientField = "to";
                    modal.suggestionIndex = -1;
                    suggestDebounce.restart();
                }
                onKeyPressed: event => modal.handleRecipientKey("to", toInput, event)
                onAccepted: {
                    if (modal.suggestions.length > 0 && modal.suggestionIndex >= 0 && modal.suggestionIndex < modal.suggestions.length)
                        modal.addRecipientTo("to", modal.suggestions[modal.suggestionIndex].email);
                    else
                        modal.addRecipientTo("to", text);
                }
            }

            StyledRect {
                implicitWidth: Math.ceil(ccBccLabel.contentWidth) + Theme.spacingM * 2
                implicitHeight: 30
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 30
                radius: 15
                color: modal.showCcBcc ? Theme.primaryContainer : Theme.surfaceContainerHigh

                StyledText {
                    id: ccBccLabel
                    anchors.centerIn: parent
                    text: I18n.tr("Cc / Bcc", "compose")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    font.pixelSize: Theme.fontSizeSmall
                    color: modal.showCcBcc ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                }

                StateLayer {
                    stateColor: Theme.primary
                    onClicked: modal.showCcBcc = !modal.showCcBcc
                }
            }
        }

        // CC chips + input.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacingXS
            visible: modal.showCcBcc && modal.ccRecipients.length > 0

            Repeater {
                model: modal.ccRecipients

                delegate: StyledRect {
                    id: ccChip
                    required property string modelData
                    width: ccRow.implicitWidth + Theme.spacingL
                    height: 26
                    radius: 13
                    color: Theme.surfaceContainerHighest

                    RowLayout {
                        id: ccRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        StyledText {
                            text: "Cc: " + ccChip.modelData
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        DankIcon {
                            name: "close"
                            size: 14
                            color: Theme.surfaceTextMedium

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: modal.removeRecipientFrom("cc", ccChip.modelData)
                            }
                        }
                    }
                }
            }
        }

        DankTextField {
            id: ccInput
            visible: modal.showCcBcc
            Layout.fillWidth: true
            iconName: "group"
            placeholderText: I18n.tr("Cc — carbon copy recipients", "compose")
            onTextChanged: {
                modal.activeRecipientField = "cc";
                modal.suggestionIndex = -1;
                suggestDebounce.restart();
            }
            onKeyPressed: event => modal.handleRecipientKey("cc", ccInput, event)
            onAccepted: {
                if (modal.suggestions.length > 0 && modal.suggestionIndex >= 0 && modal.suggestionIndex < modal.suggestions.length)
                    modal.addRecipientTo("cc", modal.suggestions[modal.suggestionIndex].email);
                else
                    modal.addRecipientTo("cc", text);
            }
        }

        // BCC chips + input.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacingXS
            visible: modal.showCcBcc && modal.bccRecipients.length > 0

            Repeater {
                model: modal.bccRecipients

                delegate: StyledRect {
                    id: bccChip
                    required property string modelData
                    width: bccRow.implicitWidth + Theme.spacingL
                    height: 26
                    radius: 13
                    color: Theme.surfaceContainerHighest

                    RowLayout {
                        id: bccRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        StyledText {
                            text: "Bcc: " + bccChip.modelData
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        DankIcon {
                            name: "close"
                            size: 14
                            color: Theme.surfaceTextMedium

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: modal.removeRecipientFrom("bcc", bccChip.modelData)
                            }
                        }
                    }
                }
            }
        }

        DankTextField {
            id: bccInput
            visible: modal.showCcBcc
            Layout.fillWidth: true
            iconName: "visibility_off"
            placeholderText: I18n.tr("Bcc — blind carbon copy recipients", "compose")
            onTextChanged: {
                modal.activeRecipientField = "bcc";
                modal.suggestionIndex = -1;
                suggestDebounce.restart();
            }
            onKeyPressed: event => modal.handleRecipientKey("bcc", bccInput, event)
            onAccepted: {
                if (modal.suggestions.length > 0 && modal.suggestionIndex >= 0 && modal.suggestionIndex < modal.suggestions.length)
                    modal.addRecipientTo("bcc", modal.suggestions[modal.suggestionIndex].email);
                else
                    modal.addRecipientTo("bcc", text);
            }
        }

        Timer {
            id: suggestDebounce
            interval: 200
            repeat: false
            onTriggered: {
                const activeText = modal.activeRecipientField === "cc" ? ccInput.text : modal.activeRecipientField === "bcc" ? bccInput.text : toInput.text;
                const q = activeText.trim();
                if (q === "") {
                    modal.suggestions = [];
                    modal.suggestionIndex = -1;
                    return;
                }
                DankMailService.searchContacts(q, modal.accountId, list => {
                    modal.suggestions = list;
                    modal.suggestionIndex = list.length > 0 ? 0 : -1;
                });
            }
        }

        // Suggestion list.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            visible: modal.suggestions.length > 0

            Repeater {
                model: modal.suggestions

                delegate: StyledRect {
                    id: sugRow
                    required property var modelData
                    required property int index
                    readonly property bool highlighted: modal.suggestionIndex === index

                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Theme.cornerRadiusSmall
                    color: highlighted ? Theme.primaryContainer : Theme.surfaceContainer

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.spacingM
                        anchors.rightMargin: Theme.spacingM
                        spacing: Theme.spacingS

                        DankIcon {
                            name: sugRow.modelData.source === "google" ? "person" : "history"
                            size: Theme.iconSizeSmall
                            color: sugRow.highlighted ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                        }

                        StyledText {
                            text: sugRow.modelData.name !== "" ? sugRow.modelData.name : sugRow.modelData.email
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: sugRow.highlighted ? Theme.onPrimaryContainer : Theme.surfaceText
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: sugRow.modelData.name !== "" ? sugRow.modelData.email : ""
                            font.pixelSize: Theme.fontSizeSmall
                            color: sugRow.highlighted ? Theme.onPrimaryContainer : Theme.surfaceTextAlpha
                            maximumLineCount: 1
                        }
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        onEntered: modal.suggestionIndex = sugRow.index
                        onClicked: modal.addRecipient(sugRow.modelData.email)
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: DankMailService.contactsNeedReauth
            text: I18n.tr("Google contact suggestions need a re-consent: run 'dmail account reauth <id>' or re-add the account.", "compose")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.warning
            wrapMode: Text.WordWrap
        }

        DankTextField {
            id: subjectField
            Layout.fillWidth: true
            iconName: "subject"
            placeholderText: I18n.tr("Subject", "compose")
        }

        // Formatting, Link, Attachment, Format Mode, and View Mode Toolbar.
        RowLayout {
            Layout.fillWidth: true
            spacing: 2

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "title"
                onEntered: composeTooltip.show(this, I18n.tr("Heading", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<h2>", "</h2>", I18n.tr("Heading", "compose")) : modal.cycleHeading()
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_bold"
                onEntered: composeTooltip.show(this, I18n.tr("Bold (Ctrl+B)", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<strong>", "</strong>", I18n.tr("bold", "compose")) : modal.wrapSelection("**", "**", I18n.tr("bold", "compose"))
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_italic"
                onEntered: composeTooltip.show(this, I18n.tr("Italic (Ctrl+I)", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<em>", "</em>", I18n.tr("italic", "compose")) : modal.wrapSelection("*", "*", I18n.tr("italic", "compose"))
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_strikethrough"
                onEntered: composeTooltip.show(this, I18n.tr("Strikethrough", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<del>", "</del>", I18n.tr("text", "compose")) : modal.wrapSelection("~~", "~~", I18n.tr("text", "compose"))
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "add_link"
                iconColor: modal.showLinkBar ? Theme.primary : Theme.surfaceText
                onEntered: composeTooltip.show(this, I18n.tr("Insert link (Ctrl+K)", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.openLinkBar()
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_list_bulleted"
                onEntered: composeTooltip.show(this, I18n.tr("Bullet list", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.insertHtmlList(false) : modal.insertLinePrefix("- ", false)
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_list_numbered"
                onEntered: composeTooltip.show(this, I18n.tr("Numbered list", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.insertHtmlList(true) : modal.insertLinePrefix("1. ", true)
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "format_quote"
                onEntered: composeTooltip.show(this, I18n.tr("Quote", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<blockquote>", "</blockquote>", I18n.tr("text", "compose")) : modal.insertLinePrefix("> ", false)
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "code"
                onEntered: composeTooltip.show(this, I18n.tr("Inline code", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("<code>", "</code>", "code") : modal.wrapSelection("`", "`", "code")
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "terminal"
                onEntered: composeTooltip.show(this, I18n.tr("Code block", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.insertCodeBlock()
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "table_chart"
                onEntered: composeTooltip.show(this, I18n.tr("Insert table", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.insertTableTemplate()
            }

            DankActionButton {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                buttonSize: 28
                iconSize: 17
                iconName: "horizontal_rule"
                onEntered: composeTooltip.show(this, I18n.tr("Horizontal divider", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.formatMode === "html" ? modal.wrapSelection("\n<hr>\n", "", "") : modal.wrapSelection("\n---\n", "", "")
            }

            Rectangle {
                visible: modal.formatMode !== "plain" && modal.activeViewMode !== "preview"
                width: 1
                height: 18
                color: Theme.outlineLight
            }

            DankActionButton {
                buttonSize: 28
                iconSize: 17
                iconName: "attach_file"
                iconColor: modal.attachments.length > 0 ? Theme.primary : Theme.surfaceText
                onEntered: composeTooltip.show(this, I18n.tr("Attach file", "compose"), "top")
                onExited: composeTooltip.hide(this)
                onClicked: modal.pickAttachments()
            }

            Item {
                Layout.fillWidth: true
            }

            // Segmented format switcher: Markdown | HTML | Plain text.
            StyledRect {
                implicitWidth: fmtSegRow.implicitWidth + 4
                implicitHeight: 28
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 28
                radius: 14
                color: Theme.surfaceContainerHigh

                Row {
                    id: fmtSegRow
                    anchors.centerIn: parent
                    spacing: 2

                    Repeater {
                        model: [
                            { "key": "markdown", "label": I18n.tr("Markdown", "compose") },
                            { "key": "html", "label": I18n.tr("HTML", "compose") },
                            { "key": "plain", "label": I18n.tr("Plain text", "compose") }
                        ]

                        delegate: StyledRect {
                            id: fmtSeg
                            required property var modelData
                            readonly property bool active: modal.formatMode === modelData.key

                            width: fmtSegTxt.implicitWidth + Theme.spacingS * 2
                            height: 24
                            radius: 12
                            color: active ? Theme.secondaryContainer : "transparent"

                            StyledText {
                                id: fmtSegTxt
                                anchors.centerIn: parent
                                text: fmtSeg.modelData.label
                                font.pixelSize: Theme.fontSizeSmall - 1
                                font.weight: fmtSeg.active ? Font.Medium : Theme.fontWeight
                                color: fmtSeg.active ? Theme.onSecondaryContainer : Theme.surfaceTextMedium
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                cornerRadius: 12
                                onClicked: modal.switchFormatMode(fmtSeg.modelData.key)
                            }
                        }
                    }
                }
            }

            // Segmented view switcher: Edit | Split | Preview (hidden in plain text).
            StyledRect {
                visible: modal.formatMode !== "plain"
                implicitWidth: viewSegRow.implicitWidth + 4
                implicitHeight: 28
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 28
                radius: 14
                color: Theme.surfaceContainerHigh

                Row {
                    id: viewSegRow
                    anchors.centerIn: parent
                    spacing: 2

                    Repeater {
                        model: [
                            { "key": "edit", "label": I18n.tr("Edit", "compose") },
                            { "key": "split", "label": I18n.tr("Split", "compose") },
                            { "key": "preview", "label": I18n.tr("Preview", "compose") }
                        ]

                        delegate: StyledRect {
                            id: viewSeg
                            required property var modelData
                            readonly property bool active: modal.viewMode === modelData.key

                            width: viewSegTxt.implicitWidth + Theme.spacingS * 2
                            height: 24
                            radius: 12
                            color: active ? Theme.primaryContainer : "transparent"

                            StyledText {
                                id: viewSegTxt
                                anchors.centerIn: parent
                                text: viewSeg.modelData.label
                                font.pixelSize: Theme.fontSizeSmall - 1
                                font.weight: viewSeg.active ? Font.Medium : Theme.fontWeight
                                color: viewSeg.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                cornerRadius: 12
                                onClicked: modal.viewMode = viewSeg.modelData.key
                            }
                        }
                    }
                }
            }
        }

        // Assisted format conversion undo bar.
        StyledRect {
            visible: modal.conversionBannerVisible
            Layout.fillWidth: true
            implicitHeight: convRow.implicitHeight + Theme.spacingXS * 2
            radius: Theme.cornerRadiusSmall
            color: Theme.surfaceContainerHigh

            RowLayout {
                id: convRow
                anchors.fill: parent
                anchors.margins: Theme.spacingXS
                anchors.leftMargin: Theme.spacingS
                spacing: Theme.spacingS

                DankIcon {
                    name: "transform"
                    size: 15
                    color: Theme.primary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("Converted from %1 to %2", "compose").arg(modal.formatDisplayName(modal.conversionFrom)).arg(modal.formatDisplayName(modal.conversionTo))
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                    elide: Text.ElideRight
                }

                StyledRect {
                    implicitWidth: keepRawLbl.implicitWidth + Theme.spacingM * 2
                    implicitHeight: 24
                    radius: 12
                    color: Theme.surfaceContainerHighest

                    StyledText {
                        id: keepRawLbl
                        anchors.centerIn: parent
                        text: I18n.tr("Keep original", "compose")
                        font.pixelSize: Theme.fontSizeSmall - 1
                        color: Theme.surfaceText
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        cornerRadius: 12
                        onClicked: modal.keepRawBeforeConversion()
                    }
                }

                StyledRect {
                    implicitWidth: undoConvLbl.implicitWidth + Theme.spacingM * 2
                    implicitHeight: 24
                    radius: 12
                    color: Theme.primaryContainer

                    StyledText {
                        id: undoConvLbl
                        anchors.centerIn: parent
                        text: I18n.tr("Undo", "undo banner")
                        font.pixelSize: Theme.fontSizeSmall - 1
                        color: Theme.onPrimaryContainer
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        cornerRadius: 12
                        onClicked: modal.undoFormatConversion()
                    }
                }

                DankActionButton {
                    buttonSize: 24
                    iconSize: 14
                    iconName: "close"
                    onClicked: modal.conversionBannerVisible = false
                }
            }
        }

        // Inline URL link insertion bar.
        StyledRect {
            visible: modal.showLinkBar
            Layout.fillWidth: true
            implicitHeight: linkRow.implicitHeight + Theme.spacingS * 2
            radius: Theme.cornerRadiusSmall
            color: Theme.surfaceContainerHigh

            RowLayout {
                id: linkRow
                anchors.fill: parent
                anchors.margins: Theme.spacingS
                spacing: Theme.spacingS

                DankTextField {
                    id: linkLabelInput
                    Layout.preferredWidth: 180
                    Layout.preferredHeight: 34
                    iconName: "label"
                    placeholderText: I18n.tr("Link text", "compose")
                    onAccepted: linkUrlInput.forceActiveFocus()
                }

                DankTextField {
                    id: linkUrlInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    iconName: "link"
                    placeholderText: I18n.tr("https://example.org", "compose")
                    onAccepted: modal.insertMarkdownLink()
                }

                StyledRect {
                    implicitWidth: Math.ceil(insertLinkText.contentWidth) + Theme.spacingM * 2
                    implicitHeight: 32
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: 32
                    radius: 16
                    color: Theme.primary

                    StyledText {
                        id: insertLinkText
                        anchors.centerIn: parent
                        text: I18n.tr("Insert link", "compose")
                        wrapMode: Text.NoWrap
                        elide: Text.ElideNone
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.primaryText
                    }

                    StateLayer {
                        stateColor: Theme.primaryText
                        onClicked: modal.insertMarkdownLink()
                    }
                }
            }
        }

        // Attachments chips.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spacingXS
            visible: modal.attachments.length > 0

            Repeater {
                model: modal.attachments

                delegate: StyledRect {
                    id: attChip
                    required property var modelData
                    required property int index
                    property bool opening: false
                    width: attRow.implicitWidth + Theme.spacingL
                    height: 28
                    radius: 14
                    color: Theme.surfaceContainerHigh
                    border.width: 1
                    border.color: Theme.outlineMedium

                    RowLayout {
                        id: attRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        Item {
                            implicitWidth: attOpenRow.implicitWidth
                            implicitHeight: 26

                            RowLayout {
                                id: attOpenRow
                                anchors.centerIn: parent
                                spacing: Theme.spacingXS

                                DankIcon {
                                    name: attChip.opening ? "progress_activity" : "attach_file"
                                    size: 14
                                    color: Theme.primary
                                }

                                StyledText {
                                    text: attChip.modelData.filename + (modal.formatSize(attChip.modelData.size) !== "" ? " · " + modal.formatSize(attChip.modelData.size) : "")
                                    font.pixelSize: Theme.fontSizeSmall
                                    maximumLineCount: 1
                                }
                            }

                            StateLayer {
                                disabled: attChip.opening
                                stateColor: Theme.primary
                                cornerRadius: 12
                                onClicked: {
                                    attChip.opening = true;
                                    DankMailService.openDraftAttachment({
                                        "id": modal.draftId,
                                        "accountId": modal.accountId,
                                        "providerMessageId": modal.providerMessageId
                                    }, attChip.modelData, resp => {
                                        attChip.opening = false;
                                        if (resp && resp.error)
                                            modal.error = resp.error;
                                    });
                                }
                            }
                        }

                        DankIcon {
                            name: "close"
                            size: 14
                            color: Theme.surfaceTextMedium

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: modal.removeAttachment(attChip.index)
                            }
                        }
                    }
                }
            }
        }

        // Editor / Split / Rich Preview area.
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.spacingS

            StyledRect {
                visible: modal.activeViewMode !== "preview"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                radius: Theme.cornerRadiusSmall
                color: Theme.surfaceContainer
                border.width: 1
                border.color: bodyInput.activeFocus ? Theme.primary : Theme.outlineLight

                DankFlickable {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingS
                    contentHeight: Math.max(bodyInput.implicitHeight, parent.height - Theme.spacingS * 2)
                    clip: true

                    TextEdit {
                        id: bodyInput
                        width: parent.width
                        height: Math.max(implicitHeight, parent.height)
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        selectByMouse: true
                        color: Theme.surfaceText
                        selectionColor: Theme.primarySelected
                        selectedTextColor: Theme.surfaceText
                        font.family: modal.formatMode === "html" ? Theme.monoFontFamily : Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium

                        Keys.onPressed: event => {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                                event.accepted = true;
                                modal.send();
                            } else if (event.matches(StandardKey.Paste)) {
                                modal.pasteIntoBody(event);
                            }
                        }

                        StyledText {
                            visible: bodyInput.text === "" && !bodyInput.activeFocus
                            text: modal.formatMode === "html" ? I18n.tr("Write HTML body… Ctrl+Enter sends", "compose") : I18n.tr("Write your message… Ctrl+Enter sends", "compose")
                            color: Theme.surfaceTextAlpha
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onPressed: mouse => {
                                modal.openEditorContextMenu(mouse.x, mouse.y);
                                mouse.accepted = true;
                            }
                        }
                    }
                }
            }

            StyledRect {
                visible: modal.activeViewMode !== "edit"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                radius: Theme.cornerRadiusSmall
                color: Theme.surfaceContainerLow
                border.width: 1
                border.color: Theme.outlineLight

                DankFlickable {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingS
                    contentHeight: Math.max(bodyPreview.implicitHeight, parent.height - Theme.spacingS * 2)
                    clip: true

                    TextEdit {
                        id: bodyPreview
                        width: parent.width
                        readOnly: true
                        selectByMouse: true
                        persistentSelection: true
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.RichText
                        color: Theme.surfaceText
                        selectionColor: Theme.primarySelected
                        selectedTextColor: Theme.surfaceText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        text: modal.formatMode === "html"
                            ? BodyFormatter.sanitizeDraftHtml(bodyInput.text)
                            : BodyFormatter.format(bodyInput.text, {
                                linkColor: String(Theme.primary),
                                quoteColor: String(Theme.surfaceTextMedium),
                                linkLabel: I18n.tr("Link", "message body"),
                                markdownItalics: true,
                                headingColor: String(Theme.primary),
                                codeBg: String(Theme.surfaceContainer),
                                tableHeaderColor: String(Theme.surfaceContainerHigh),
                                monoFont: String(Theme.monoFontFamily),
                                monoSize: Theme.fontSizeSmall
                            })
                        onLinkActivated: link => {
                            const clean = BodyFormatter.unwrapUrl ? BodyFormatter.unwrapUrl(link) : link;
                            if (BodyFormatter.safeUrl(clean))
                                DankMailService.openExternalUrl(clean);
                        }

                        Keys.onPressed: event => {
                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                                const sel = BodyFormatter.stripSoftBreaks(bodyPreview.selectedText);
                                if (sel !== "") {
                                    DankMailService.copyText(sel);
                                    event.accepted = true;
                                }
                            }
                        }

                        HoverHandler {
                            cursorShape: bodyPreview.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onPressed: mouse => {
                                modal.openPreviewContextMenu(mouse.x, mouse.y);
                                mouse.accepted = true;
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingS

            StyledRect {
                visible: (modal.draftId !== "" || modal.hasContent()) && !modal.confirmDiscard
                implicitWidth: Math.ceil(discardLabel.contentWidth) + Theme.spacingL * 2
                implicitHeight: 36
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 36
                radius: 18
                color: Theme.withAlpha(Theme.error, 0.14)

                StyledText {
                    id: discardLabel
                    anchors.centerIn: parent
                    text: I18n.tr("Discard draft", "compose")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.error
                }

                StateLayer {
                    stateColor: Theme.error
                    onClicked: {
                        if (modal.hasContent() || modal.draftId !== "")
                            modal.confirmDiscard = true;
                        else
                            modal.discardDraft();
                    }
                }
            }

            RowLayout {
                visible: modal.confirmDiscard
                spacing: Theme.spacingXS

                StyledRect {
                    implicitWidth: Math.ceil(confirmDiscardLbl.contentWidth) + Theme.spacingL * 2
                    implicitHeight: 36
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: 36
                    radius: 18
                    color: Theme.error

                    StyledText {
                        id: confirmDiscardLbl
                        anchors.centerIn: parent
                        text: I18n.tr("Discard?", "compose")
                        wrapMode: Text.NoWrap
                        elide: Text.ElideNone
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.DemiBold
                        color: Theme.surface
                    }

                    StateLayer {
                        stateColor: Theme.surface
                        onClicked: modal.discardDraft()
                    }
                }

                StyledRect {
                    implicitWidth: Math.ceil(cancelDiscardLbl.contentWidth) + Theme.spacingL * 2
                    implicitHeight: 36
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: 36
                    radius: 18
                    color: Theme.surfaceContainerHigh

                    StyledText {
                        id: cancelDiscardLbl
                        anchors.centerIn: parent
                        text: I18n.tr("Cancel", "compose")
                        wrapMode: Text.NoWrap
                        elide: Text.ElideNone
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceText
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        onClicked: modal.confirmDiscard = false
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: modal.error
                visible: modal.error !== ""
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.error
                wrapMode: Text.WordWrap
            }

            Item {
                Layout.fillWidth: modal.error === ""
            }

            StyledRect {
                readonly property bool canSave: !modal.savingDraft && modal.accountId !== "" && (modal.recipients.length > 0 || modal.ccRecipients.length > 0 || modal.bccRecipients.length > 0 || subjectField.text.trim() !== "" || bodyInput.text.trim() !== "" || modal.attachments.length > 0)
                implicitWidth: Math.ceil(saveDraftLabel.contentWidth) + Theme.spacingL * 2
                implicitHeight: 36
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 36
                radius: 18
                color: Theme.surfaceContainerHigh
                opacity: canSave ? 1 : 0.6

                StyledText {
                    id: saveDraftLabel
                    anchors.centerIn: parent
                    text: modal.savingDraft ? I18n.tr("Saving…", "compose") : I18n.tr("Save draft", "compose")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    font.pixelSize: Theme.fontSizeSmall
                    color: parent.canSave ? Theme.surfaceText : Theme.surfaceTextMedium
                }

                StateLayer {
                    disabled: !parent.canSave
                    stateColor: Theme.primary
                    onClicked: modal.saveDraft(false)
                }
            }

            StyledRect {
                readonly property bool ready: (modal.recipients.length + modal.ccRecipients.length + modal.bccRecipients.length + (toInput.text.trim() !== "" ? 1 : 0) + (ccInput.text.trim() !== "" ? 1 : 0) + (bccInput.text.trim() !== "" ? 1 : 0)) > 0 && (bodyInput.text.trim() !== "" || modal.attachments.length > 0) && !modal.sending
                implicitWidth: Math.ceil(sendComposeLabel.contentWidth) + Theme.spacingXL * 2
                implicitHeight: 36
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 36
                radius: 18
                color: ready ? Theme.primary : Theme.surfaceContainerHighest
                opacity: ready ? 1 : 0.6

                StyledText {
                    id: sendComposeLabel
                    anchors.centerIn: parent
                    text: modal.sending ? I18n.tr("Sending…", "quick reply") : I18n.tr("Send", "quick reply")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: parent.ready ? Theme.primaryText : Theme.surfaceTextMedium
                }

                StateLayer {
                    disabled: !parent.ready
                    stateColor: Theme.primaryText
                    onClicked: modal.send()
                }
            }
        }
    }

    DankTooltip {
        id: composeTooltip
    }

    AttachDropArea {
        anchors.fill: parent
        onFilesDropped: paths => modal.addAttachmentFiles(paths)
        onLinksSkipped: count => modal.noteSkippedLinks(count)
    }
}
