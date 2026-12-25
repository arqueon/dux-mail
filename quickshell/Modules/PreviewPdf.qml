pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Pdf
import qs.Common
import qs.Services
import qs.Widgets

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

    readonly property int status: pdfDoc.status
    readonly property bool ready: pdfDoc.status === PdfDocument.Ready
    readonly property bool failed: pdfDoc.status === PdfDocument.Error
    readonly property int pageCount: pdfDoc.pageCount
    readonly property int currentPage: view.currentPage
    property var outlineItems: []
    readonly property bool hasOutline: outlineItems.length > 0
    readonly property int matchCount: view.searchModel ? view.searchModel.count : 0
    readonly property int currentMatch: view.searchModel ? view.searchModel.currentResult : -1

    signal copiedNotice(string message)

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
        if (typeof view.copySelectionToClipboard === "function")
            view.copySelectionToClipboard();
    }

    function copyCurrentPageText() {
        if (pdfDoc.status !== PdfDocument.Ready || pdfDoc.pageCount <= 0)
            return;
        const sel = pdfDoc.getAllText(currentPage);
        const txt = sel && sel.text ? String(sel.text).trim() : "";
        if (txt === "") {
            copiedNotice(I18n.tr("No selectable text on this page", "attachment preview"));
            return;
        }
        DankMailService.copyText(txt);
        copiedNotice(I18n.tr("Copied page %1", "attachment preview").arg(currentPage + 1));
    }

    function copyAllText() {
        if (pdfDoc.status !== PdfDocument.Ready || pdfDoc.pageCount <= 0)
            return;
        const parts = [];
        for (let p = 0; p < pdfDoc.pageCount; p++) {
            const sel = pdfDoc.getAllText(p);
            const txt = sel && sel.text ? String(sel.text).trim() : "";
            if (txt !== "")
                parts.push(txt);
        }
        if (parts.length === 0) {
            copiedNotice(I18n.tr("No selectable text in this PDF", "attachment preview"));
            return;
        }
        DankMailService.copyText(parts.join("\n\n"));
        copiedNotice(I18n.tr("Copied all text", "attachment preview"));
    }

    function copySelectionOrAll() {
        if (pdfDoc.status !== PdfDocument.Ready)
            return false;
        if (typeof view.copySelectionToClipboard === "function") {
            view.copySelectionToClipboard();
            copiedNotice(I18n.tr("Copied selection", "attachment preview"));
            return true;
        }
        copyAllText();
        return true;
    }

    function openContextMenu(targetItem, mx, my) {
        if (pdfDoc.status !== PdfDocument.Ready)
            return;
        const items = [
            {
                "label": I18n.tr("Copy selection", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => {
                    root.copySelection();
                    root.copiedNotice(I18n.tr("Copied selection", "attachment preview"));
                }
            },
            {
                "label": I18n.tr("Select all", "context menu"),
                "icon": "select_all",
                "shortcut": "Ctrl+A",
                "action": () => root.selectAll()
            },
            { "separator": true },
            {
                "label": I18n.tr("Copy current page", "context menu"),
                "icon": "description",
                "action": () => root.copyCurrentPageText()
            },
            {
                "label": I18n.tr("Copy all pages", "context menu"),
                "icon": "library_books",
                "action": () => root.copyAllText()
            }
        ];
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onRevisionChanged: {
        if (pdfDoc.status !== PdfDocument.Ready && pdfDoc.status !== PdfDocument.Error)
            return;
        restorePage = currentPage;
        reloading = true;
        reloading = false;
    }
    onSourceChanged: restorePage = -1
    onZoomChanged: applyView()
    onAngleChanged: applyView()
    onWidthChanged: applyView()
    onHeightChanged: applyView()

    DankContextMenu {
        id: ctxMenu
    }

    PdfDocument {
        id: pdfDoc

        source: root.reloading ? "" : root.source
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
