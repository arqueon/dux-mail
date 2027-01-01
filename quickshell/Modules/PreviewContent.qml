import QtQuick
import qs.Common
import qs.Services

Item {
    id: root

    property string path: ""
    property string mime: ""
    property string name: ""
    property string kind: ""
    property int revision: 0
    property real zoom: 1
    property real angle: 0
    property bool outlineOpen: false
    property string findQuery: ""
    property real mediaVolume: 0.8
    property bool mediaMuted: false
    property bool autoPlay: true
    property bool activeForShortcuts: true
    property var tooltipHost: null

    readonly property var pageView: pdfLoader.item
    readonly property var mediaView: mediaLoader.item
    readonly property var textView: textLoader.item
    readonly property var docView: docLoader.item
    readonly property var tableView: tableLoader.item
    readonly property var slidesView: slidesLoader.item
    readonly property bool pdfFailed: pdfLoader.status === Loader.Error || pageView?.failed === true
    readonly property bool mediaFailed: mediaLoader.status === Loader.Error || mediaView?.failed === true
    readonly property bool hasSelection: (kind === "pdf" || kind === "document" || kind === "slides") && activeTextViewer()?.hasSelection === true
    readonly property bool canCopyText: {
        if (path === "")
            return false;
        switch (kind) {
        case "pdf":
            return pageView?.ready === true;
        case "text":
            return textView && !textView.binary && textView.errorText === "";
        case "document":
            return docView && docView.errorText === "" && (docView.blocks?.length ?? 0) > 0;
        case "table":
            return tableView && tableView.errorText === "" && ((tableView.columns?.length ?? 0) > 0 || (tableView.displayRows?.length ?? 0) > 0);
        case "slides":
            return slidesView && slidesView.errorText === "" && (slidesView.slideCount ?? 0) > 0;
        default:
            return false;
        }
    }

    signal mediaVolumeEdited(real volume)
    signal mediaMutedEdited(bool muted)
    signal copiedNotice(string message)

    function activeTextViewer() {
        switch (kind) {
        case "pdf":
            return pageView;
        case "text":
            return textView;
        case "document":
            return docView;
        case "table":
            return tableView;
        case "slides":
            return slidesView;
        default:
            return null;
        }
    }

    function selectAll() {
        const v = activeTextViewer();
        if (v && typeof v.selectAll === "function")
            v.selectAll();
    }

    function copySelectionOrAll() {
        const v = activeTextViewer();
        if (v && typeof v.copySelectionOrAll === "function")
            return v.copySelectionOrAll();
        if (v && typeof v.copyAllText === "function") {
            v.copyAllText();
            return true;
        }
        return false;
    }

    function clearSelection() {
        const v = activeTextViewer();
        if (v && typeof v.clearSelection === "function")
            v.clearSelection();
    }

    function copyAllText() {
        const v = activeTextViewer();
        if (v && typeof v.copyAllText === "function")
            v.copyAllText();
    }

    Loader {
        id: pdfLoader

        anchors.fill: parent
        active: root.kind === "pdf" && root.path !== "" && PdfService.available
        source: active ? "PreviewPdf.qml" : ""
        onLoaded: {
            item.source = Qt.binding(() => Paths.toFileUrl(root.path));
            item.revision = Qt.binding(() => root.revision);
            item.zoom = Qt.binding(() => root.zoom);
            item.angle = Qt.binding(() => root.angle);
            item.outlineOpen = Qt.binding(() => root.outlineOpen);
            item.searchQuery = Qt.binding(() => root.findQuery);
            item.activeForShortcuts = Qt.binding(() => root.activeForShortcuts);
            item.copiedNotice.connect(msg => root.copiedNotice(msg));
        }
    }

    Loader {
        id: mediaLoader

        anchors.fill: parent
        active: (root.kind === "video" || root.kind === "audio") && root.path !== "" && MediaService.available
        source: active ? "PreviewMedia.qml" : ""
        onLoaded: {
            item.autoPlay = Qt.binding(() => root.autoPlay);
            item.source = Qt.binding(() => Paths.toFileUrl(root.path));
            item.isAudio = Qt.binding(() => root.kind === "audio");
            item.title = Qt.binding(() => root.name);
            item.volume = Qt.binding(() => root.mediaVolume);
            item.muted = Qt.binding(() => root.mediaMuted);
            item.tooltipHost = Qt.binding(() => root.tooltipHost);
            item.volumeEdited.connect(v => root.mediaVolumeEdited(v));
            item.mutedEdited.connect(m => root.mediaMutedEdited(m));
        }
    }

    Loader {
        id: textLoader

        anchors.fill: parent
        active: root.kind === "text" && root.path !== ""
        source: active ? "PreviewText.qml" : ""
        onLoaded: {
            item.path = Qt.binding(() => root.path);
            item.revision = Qt.binding(() => root.revision);
            item.fileName = Qt.binding(() => root.name);
            item.searchQuery = Qt.binding(() => root.findQuery);
            item.tooltipHost = Qt.binding(() => root.tooltipHost);
            item.copiedNotice.connect(msg => root.copiedNotice(msg));
        }
    }

    Loader {
        id: docLoader

        anchors.fill: parent
        active: root.kind === "document" && root.path !== ""
        source: active ? "PreviewDocument.qml" : ""
        onLoaded: {
            item.mime = Qt.binding(() => root.mime);
            item.path = Qt.binding(() => root.path);
            item.revision = Qt.binding(() => root.revision);
            item.outlineOpen = Qt.binding(() => root.outlineOpen);
            item.tooltipHost = Qt.binding(() => root.tooltipHost);
            item.copiedNotice.connect(msg => root.copiedNotice(msg));
        }
    }

    Loader {
        id: tableLoader

        anchors.fill: parent
        active: root.kind === "table" && root.path !== ""
        source: active ? "PreviewTable.qml" : ""
        onLoaded: {
            item.mime = Qt.binding(() => root.mime);
            item.path = Qt.binding(() => root.path);
            item.revision = Qt.binding(() => root.revision);
            item.tooltipHost = Qt.binding(() => root.tooltipHost);
            item.copiedNotice.connect(msg => root.copiedNotice(msg));
        }
    }

    Loader {
        id: slidesLoader

        anchors.fill: parent
        active: root.kind === "slides" && root.path !== ""
        source: active ? "PreviewSlides.qml" : ""
        onLoaded: {
            item.mime = Qt.binding(() => root.mime);
            item.path = Qt.binding(() => root.path);
            item.revision = Qt.binding(() => root.revision);
            item.outlineOpen = Qt.binding(() => root.outlineOpen);
            item.tooltipHost = Qt.binding(() => root.tooltipHost);
            item.copiedNotice.connect(msg => root.copiedNotice(msg));
        }
    }
}
