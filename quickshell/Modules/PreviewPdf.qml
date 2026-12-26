pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Pdf
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

Item {
    id: root

    property url source: ""
    property int revision: 0
    property bool reloading: false
    property int restorePage: -1
    property real zoom: 1
    property real angle: 0
    property real fitScale: 1
    property bool outlineOpen: false
    property string searchQuery: ""
    property bool activeForShortcuts: true

    readonly property int status: pdfDoc.status
    readonly property bool ready: pdfDoc.status === PdfDocument.Ready
    readonly property bool failed: pdfDoc.status === PdfDocument.Error
    readonly property int pageCount: pdfDoc.pageCount
    readonly property int currentPage: view.currentPage
    property var outlineItems: []
    readonly property bool hasOutline: outlineItems.length > 0
    readonly property int matchCount: view.searchModel ? view.searchModel.count : 0
    readonly property int currentMatch: view.searchModel ? view.searchModel.currentResult : -1
    readonly property string selectedText: String(view.selectedText || "").trim()
    readonly property bool hasSelection: selectedText !== ""
    readonly property int localCopyMaxChars: 2 * 1024 * 1024
    readonly property int localCopyPagesPerTurn: 20
    property int localCopyRun: 0

    signal copiedNotice(string message)

    function textFieldFocused() {
        const f = Window.window ? Window.window.activeFocusItem : null;
        if (!f)
            return false;
        return f.cursorPosition !== undefined || f.echoMode !== undefined;
    }

    function findActiveSelectionText() {
        if (selectedText !== "")
            return selectedText;
        let found = "";
        const visit = (item, depth) => {
            if (!item || depth > 5 || found !== "")
                return;
            if (item.selection && item.selection.text) {
                const t = String(item.selection.text).trim();
                if (t !== "") {
                    found = t;
                    return;
                }
            }
            const kids = item.children;
            if (kids) {
                for (let i = 0; i < kids.length && found === ""; i++)
                    visit(kids[i], depth + 1);
            }
            if (item.contentItem && found === "")
                visit(item.contentItem, depth + 1);
        };
        visit(view, 0);
        return found;
    }

    function clearSelection() {
        const visit = (item, depth) => {
            if (!item || depth > 5)
                return;
            if (item.selection && typeof item.selection.clear === "function")
                item.selection.clear();
            const kids = item.children;
            if (kids) {
                for (let i = 0; i < kids.length; i++)
                    visit(kids[i], depth + 1);
            }
            if (item.contentItem)
                visit(item.contentItem, depth + 1);
        };
        visit(view, 0);
        view.selectedText = "";
    }

    function rebuildOutline() {
        const items = [];
        const collect = (parent, depth) => {
            const count = parent ? bookmarks.rowCount(parent) : bookmarks.rowCount();
            for (let row = 0; row < count && items.length < 2000; row++) {
                const idx = parent ? bookmarks.index(row, 0, parent) : bookmarks.index(row, 0);
                items.push({
                    "title": String(bookmarks.data(idx, Qt.UserRole) ?? ""),
                    "page": Number(bookmarks.data(idx, Qt.UserRole + 2) ?? 0),
                    "level": depth
                });
                if (depth < 16)
                    collect(idx, depth + 1);
            }
        };
        collect(null, 0);
        outlineItems = items;
    }

    function applyView() {
        if (pdfDoc.status !== PdfDocument.Ready || viewHost.width < 2 || viewHost.height < 2)
            return;
        view.scaleToPage(viewHost.width, viewHost.height);
        fitScale = view.renderScale;
        view.renderScale = fitScale * zoom;
        view.pageRotation = angle;
    }

    function goToPage(page) {
        if (pdfDoc.status !== PdfDocument.Ready || pdfDoc.pageCount <= 0)
            return;
        const clamped = Math.max(0, Math.min(pdfDoc.pageCount - 1, page));
        view.goToPage(clamped);
    }

    function stepPage(delta) {
        goToPage(currentPage + delta);
    }

    function scrollPage(direction) {
        stepPage(direction);
    }

    function firstPage() {
        goToPage(0);
    }

    function lastPage() {
        goToPage(pdfDoc.pageCount - 1);
    }

    function searchNext() {
        if (matchCount > 0)
            view.searchForward();
    }

    function searchPrev() {
        if (matchCount > 0)
            view.searchBack();
    }

    function selectAll() {
        if (pdfDoc.status !== PdfDocument.Ready)
            return;
        if (typeof view.selectAll === "function")
            view.selectAll();
    }

    function copySelection() {
        const sel = findActiveSelectionText();
        if (sel !== "") {
            DankMailService.copyText(sel);
            copiedNotice(I18n.tr("Copied selection", "attachment preview"));
            return true;
        }
        return false;
    }

    function copyCurrentPageText() {
        if (pdfDoc.status !== PdfDocument.Ready || pdfDoc.pageCount <= 0)
            return;
        const pageNum = currentPage + 1;
        const localPath = Paths.strip(source);
        DankMailService.extractPdfText(localPath, pageNum, resp => {
            if (!root)
                return;
            if (resp && !resp.error && resp.result) {
                const txt = String(resp.result.text || "").trim();
                if (txt === "") {
                    root.copiedNotice(I18n.tr("No selectable text on this page", "attachment preview"));
                    return;
                }
                DankMailService.copyText(txt);
                root.copiedNotice(I18n.tr("Copied page %1", "attachment preview").arg(pageNum));
                return;
            }
            root.copyPageLocally(pageNum - 1);
        });
    }

    // Without pdftotext (poppler is optional) or without the daemon, the text
    // comes from Qt's own PDF engine, off a selection the reader never sees.
    function pageText(page) {
        extractor.page = page;
        extractor.selectAll();
        const text = PreviewView.cleanSelectedText(extractor.text).trim();
        extractor.clear();
        return text;
    }

    function copyPageLocally(page) {
        const txt = pageText(page);
        if (txt === "") {
            copiedNotice(I18n.tr("No selectable text on this page", "attachment preview"));
            return;
        }
        DankMailService.copyText(txt);
        copiedNotice(I18n.tr("Copied page %1", "attachment preview").arg(page + 1));
    }

    // Reads a few pages per turn so a long document does not freeze the window.
    function copyAllPagesLocally() {
        const run = ++localCopyRun;
        const parts = [];
        let size = 0;
        let page = 0;
        const step = () => {
            if (!root || run !== root.localCopyRun || pdfDoc.status !== PdfDocument.Ready)
                return;
            const stop = Math.min(pdfDoc.pageCount, page + root.localCopyPagesPerTurn);
            for (; page < stop && size < root.localCopyMaxChars; page++) {
                const text = root.pageText(page);
                if (text === "")
                    continue;
                parts.push(text);
                size += text.length;
            }
            if (page < pdfDoc.pageCount && size < root.localCopyMaxChars) {
                Qt.callLater(step);
                return;
            }
            if (parts.length === 0) {
                root.copiedNotice(I18n.tr("No selectable text in this PDF", "attachment preview"));
                return;
            }
            DankMailService.copyText(parts.join("\n\n"));
            root.copiedNotice(page < pdfDoc.pageCount
                ? I18n.tr("Copied text (first 2 MB)", "attachment preview")
                : I18n.tr("Copied all text", "attachment preview"));
        };
        step();
    }

    function copyAllText() {
        if (pdfDoc.status !== PdfDocument.Ready || pdfDoc.pageCount <= 0)
            return;
        const localPath = Paths.strip(source);
        DankMailService.extractPdfText(localPath, 0, resp => {
            if (!root)
                return;
            if (resp && !resp.error && resp.result) {
                const txt = String(resp.result.text || "").trim();
                if (txt === "") {
                    root.copiedNotice(I18n.tr("No selectable text in this PDF", "attachment preview"));
                    return;
                }
                DankMailService.copyText(txt);
                root.copiedNotice(resp.result.truncated
                    ? I18n.tr("Copied text (first 2 MB)", "attachment preview")
                    : I18n.tr("Copied all text", "attachment preview"));
                return;
            }
            root.copyAllPagesLocally();
        });
    }

    function copySelectionOrAll() {
        if (pdfDoc.status !== PdfDocument.Ready)
            return false;
        if (copySelection())
            return true;
        copyAllText();
        return true;
    }

    function openContextMenu(targetItem, mx, my) {
        if (pdfDoc.status !== PdfDocument.Ready)
            return;
        const sel = findActiveSelectionText();
        const items = [];
        if (sel !== "") {
            items.push({
                "label": I18n.tr("Copy selection", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => root.copySelection()
            });
            items.push({
                "label": I18n.tr("Clear selection", "context menu"),
                "icon": "deselect",
                "shortcut": "Esc",
                "action": () => root.clearSelection()
            });
            items.push({ "separator": true });
        }
        items.push({
            "label": I18n.tr("Select all", "context menu"),
            "icon": "select_all",
            "shortcut": "Ctrl+A",
            "action": () => root.selectAll()
        });
        items.push({ "separator": true });
        items.push({
            "label": I18n.tr("Copy current page", "context menu"),
            "icon": "description",
            "action": () => root.copyCurrentPageText()
        });
        items.push({
            "label": I18n.tr("Copy all pages", "context menu"),
            "icon": "library_books",
            "action": () => root.copyAllText()
        });
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onRevisionChanged: {
        if (pdfDoc.status !== PdfDocument.Ready && pdfDoc.status !== PdfDocument.Error)
            return;
        restorePage = currentPage;
        reloading = true;
        reloading = false;
    }
    onSourceChanged: {
        restorePage = -1;
        localCopyRun++;
        clearSelection();
    }
    onZoomChanged: applyView()
    onAngleChanged: applyView()
    onWidthChanged: applyView()
    onHeightChanged: applyView()

    // Intercept Ctrl+C ahead of QQuickPdfSelection::keyPressEvent so the
    // selection lands in Dux Shell's clipboard (dms cl copy) instead of Qt's
    // Wayland QClipboard alone.
    Shortcut {
        sequences: [StandardKey.Copy]
        enabled: root.activeForShortcuts && root.visible && root.ready && root.hasSelection && !root.textFieldFocused()
        onActivated: root.copySelection()
    }

    DankContextMenu {
        id: ctxMenu
    }

    PdfDocument {
        id: pdfDoc

        source: root.reloading ? "" : root.source
    }

    PdfSelection {
        id: extractor

        visible: false
        document: pdfDoc
    }

    PdfBookmarkModel {
        id: bookmarks

        document: pdfDoc
    }

    Connections {
        target: bookmarks

        function onModelReset() {
            root.rebuildOutline();
        }
        function onRowsInserted() {
            root.rebuildOutline();
        }
        function onRowsRemoved() {
            root.rebuildOutline();
        }
    }

    PreviewOutline {
        id: outlinePanel

        visible: root.outlineOpen && root.hasOutline
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        maximumWidth: 260
        items: root.outlineItems
        isCurrent: item => item.page === root.currentPage
        onActivated: (index, item) => root.goToPage(item.page)
    }

    Item {
        id: viewHost

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: outlinePanel.visible ? outlinePanel.right : parent.left
        anchors.leftMargin: outlinePanel.visible ? Theme.spacingS : 0
        anchors.right: parent.right

        onWidthChanged: root.applyView()
        onHeightChanged: root.applyView()

        PdfMultiPageView {
            id: view

            anchors.fill: parent
            document: pdfDoc
            searchString: root.searchQuery
            focus: false
            activeFocusOnTab: false
            onDocumentChanged: root.applyView()
            Component.onCompleted: root.applyView()
        }

        // Plain left-click (without drag) clears active PDF selection — Qt's
        // PdfMultiPageView only clears selection on touchscreen taps by default.
        // DragThreshold ensures dragging to select text cancels the tap.
        TapHandler {
            acceptedButtons: Qt.LeftButton
            gesturePolicy: TapHandler.DragThreshold
            grabPermissions: PointerHandler.ApprovesTakeOverByAnything
            onTapped: {
                if (root.hasSelection)
                    Qt.callLater(() => root.clearSelection());
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: mouse => {
                root.openContextMenu(viewHost, mouse.x, mouse.y);
                mouse.accepted = true;
            }
        }
    }

    Connections {
        target: pdfDoc

        function onStatusChanged() {
            root.applyView();
            if (pdfDoc.status === PdfDocument.Ready && root.restorePage >= 0) {
                const page = root.restorePage;
                root.restorePage = -1;
                root.goToPage(page);
            }
        }
    }
}
