pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

StyledRect {
    id: pane

    property var attachment: null
    property string cachedPath: ""
    property string resolvedMime: ""
    property bool fetching: false
    property string fetchError: ""
    property bool largeViewOpen: false
    property int attachmentIndex: 0
    property int attachmentCount: 0
    property var tooltipHost: null

    property bool sourceMode: false
    property bool outlineOpen: false
    property bool findOpen: false
    property string findQuery: ""
    property real zoom: 1
    property real mediaVolume: 0.8
    property bool mediaMuted: false
    property int revision: 0

    readonly property string name: attachment?.filename ?? ""
    readonly property string mime: resolvedMime !== "" ? resolvedMime : (attachment?.mimeType ?? "")
    readonly property string kind: cachedPath !== "" ? PreviewView.kindFor(mime, name) : ""
    readonly property bool animatedImage: kind === "image" && PreviewView.isAnimatedImage(mime, name)
    readonly property string effectiveKind: (sourceMode && (kind === "document" || kind === "table")) ? "text" : kind

    readonly property var pageView: previewContent.pageView
    readonly property var mediaView: previewContent.mediaView
    readonly property var textView: previewContent.textView
    readonly property var docView: previewContent.docView
    readonly property var tableView: previewContent.tableView
    readonly property var slidesView: previewContent.slidesView
    readonly property bool canCopyText: !fetching && fetchError === "" && previewContent.canCopyText
    readonly property bool canCopyImage: !fetching && fetchError === "" && effectiveKind === "image" && cachedPath !== "" && errorMessage === ""
    readonly property bool hasSelection: previewContent.hasSelection

    readonly property bool hasOutline: {
        if (effectiveKind === "pdf")
            return pageView?.hasOutline === true;
        if (effectiveKind === "document")
            return docView?.hasOutline === true;
        if (effectiveKind === "slides")
            return (slidesView?.slideCount ?? 0) > 1;
        return false;
    }
    readonly property bool canToggleSource: {
        if (kind === "document")
            return docView?.sourceToggle === true || sourceMode;
        if (kind === "table")
            return tableView?.sourceToggle === true || sourceMode;
        return false;
    }
    readonly property bool canSearch: effectiveKind === "pdf" || effectiveKind === "text"
    readonly property int activeMatchCount: effectiveKind === "pdf" ? (pageView?.matchCount ?? 0) : (textView?.matchCount ?? 0)
    readonly property int activeMatchIndex: effectiveKind === "pdf" ? (pageView?.currentMatch ?? -1) : (textView?.currentMatch ?? -1)
    readonly property bool showTools: !fetching && fetchError === "" && cachedPath !== "" && (effectiveKind === "pdf" || hasOutline || canToggleSource || canSearch || canCopyText || canCopyImage)

    readonly property string errorMessage: {
        if (fetchError !== "")
            return fetchError;
        if (cachedPath === "" || fetching)
            return "";
        if (effectiveKind === "")
            return I18n.tr("No built-in preview for this file type", "attachment preview");
        if (effectiveKind === "pdf" && PdfService.unavailable)
            return I18n.tr("PDF preview requires Qt PDF support", "attachment preview");
        if ((effectiveKind === "video" || effectiveKind === "audio") && MediaService.unavailable)
            return I18n.tr("Media preview requires Qt Multimedia support", "attachment preview");
        if ((effectiveKind === "image" && !animatedImage && staticImage.status === Image.Error)
                || (effectiveKind === "image" && animatedImage && animImage.status === AnimatedImage.Error)
                || (effectiveKind === "pdf" && previewContent.pdfFailed)
                || ((effectiveKind === "video" || effectiveKind === "audio") && previewContent.mediaFailed))
            return I18n.tr("Could not preview this file", "attachment preview");
        return "";
    }

    signal expandRequested()
    signal openExternalRequested()
    signal saveRequested()
    signal stepAttachmentRequested(int delta)
    signal closeRequested()
    signal copiedNotice(string message)

    color: Theme.surfaceContainerLow

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    function resetViewerState() {
        if (mediaView)
            mediaView.stopPlayback();
        sourceMode = false;
        outlineOpen = false;
        findOpen = false;
        findQuery = "";
        zoom = 1;
    }

    function openFind() {
        if (!canSearch)
            return;
        findOpen = true;
        findBar.focusField();
    }

    function closeFind() {
        findOpen = false;
        findQuery = "";
    }

    function stepSearch(delta) {
        if (effectiveKind === "pdf" && pageView) {
            if (delta > 0)
                pageView.searchNext();
            else
                pageView.searchPrev();
            return;
        }
        if (effectiveKind === "text" && textView)
            textView.stepMatch(delta);
    }

    function selectAll() {
        previewContent.selectAll();
    }

    function copySelectionOrAll() {
        return previewContent.copySelectionOrAll();
    }

    function copyAllText() {
        previewContent.copyAllText();
    }

    function clearSelection() {
        previewContent.clearSelection();
    }

    function copyCurrentImage() {
        if (!canCopyImage)
            return;
        DankMailService.copyImage(cachedPath, resp => {
            if (resp && resp.error)
                pane.copiedNotice(I18n.tr("Could not copy image: %1", "attachment preview").arg(String(resp.error)));
            else
                pane.copiedNotice(I18n.tr("Image copied", "attachment preview"));
        });
    }

    function openImageContextMenu(targetItem, mx, my) {
        if (!canCopyImage)
            return;
        imageCtxMenu.openAt(targetItem, mx, my, [
            {
                "label": I18n.tr("Copy image", "context menu"),
                "icon": "image",
                "shortcut": "Ctrl+C",
                "action": () => pane.copyCurrentImage()
            },
            { "separator": true },
            {
                "label": I18n.tr("Open with app", "attachment preview"),
                "icon": "open_in_new",
                "action": () => pane.openExternalRequested()
            },
            {
                "label": I18n.tr("Save as…", "attachment preview"),
                "icon": "download",
                "action": () => pane.saveRequested()
            }
        ]);
    }

    onCachedPathChanged: {
        resetViewerState();
        if (cachedPath === "")
            return;
        const k = PreviewView.kindFor(mime, name);
        if (k === "pdf")
            PdfService.ensureProbed();
        else if (k === "video" || k === "audio")
            MediaService.ensureProbed();
        else if (k === "text")
            SyntaxService.ensureProbed();
    }

    onLargeViewOpenChanged: {
        if (largeViewOpen && mediaView)
            mediaView.pausePlayback();
    }

    onVisibleChanged: {
        if (!visible && mediaView)
            mediaView.stopPlayback();
    }

    Component.onDestruction: {
        if (mediaView)
            mediaView.stopPlayback();
    }

    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A && canCopyText) {
            selectAll();
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C && canCopyText) {
            copySelectionOrAll();
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C && canCopyImage) {
            copyCurrentImage();
            event.accepted = true;
        }
    }

    DankContextMenu {
        id: imageCtxMenu
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.spacingM
        spacing: Theme.spacingS

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            spacing: Theme.spacingXS

            DankActionButton {
                id: prevAttBtn
                visible: pane.attachmentCount > 1
                buttonSize: 28
                iconSize: 16
                iconName: "chevron_left"
                onClicked: pane.stepAttachmentRequested(-1)
                onEntered: pane.showTip(prevAttBtn, I18n.tr("Previous attachment", "attachment preview"))
                onExited: pane.hideTip(prevAttBtn)
            }

            DankActionButton {
                id: nextAttBtn
                visible: pane.attachmentCount > 1
                buttonSize: 28
                iconSize: 16
                iconName: "chevron_right"
                onClicked: pane.stepAttachmentRequested(1)
                onEntered: pane.showTip(nextAttBtn, I18n.tr("Next attachment", "attachment preview"))
                onExited: pane.hideTip(nextAttBtn)
            }

            Column {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    width: parent.width
                    text: pane.name
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                }

                StyledText {
                    width: parent.width
                    visible: pane.attachmentCount > 1
                    text: I18n.tr("%1 of %2", "attachment preview").arg(pane.attachmentIndex + 1).arg(pane.attachmentCount)
                    color: Theme.surfaceTextMedium
                    font.pixelSize: Theme.fontSizeSmall - 1
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            DankActionButton {
                id: expandBtn
                visible: pane.cachedPath !== "" && pane.kind !== ""
                buttonSize: 28
                iconSize: 16
                iconName: "open_in_full"
                onClicked: pane.expandRequested()
                onEntered: pane.showTip(expandBtn, I18n.tr("Open in large view", "attachment preview"))
                onExited: pane.hideTip(expandBtn)
            }

            DankActionButton {
                id: openAppBtn
                visible: pane.attachment !== null
                buttonSize: 28
                iconSize: 16
                iconName: "open_in_new"
                onClicked: pane.openExternalRequested()
                onEntered: pane.showTip(openAppBtn, I18n.tr("Open with app", "attachment preview"))
                onExited: pane.hideTip(openAppBtn)
            }

            DankActionButton {
                id: saveBtn
                visible: pane.attachment !== null
                buttonSize: 28
                iconSize: 16
                iconName: "download"
                onClicked: pane.saveRequested()
                onEntered: pane.showTip(saveBtn, I18n.tr("Save as…", "attachment preview"))
                onExited: pane.hideTip(saveBtn)
            }

            DankActionButton {
                id: closeBtn
                buttonSize: 28
                iconSize: 16
                iconName: "close"
                onClicked: pane.closeRequested()
                onEntered: pane.showTip(closeBtn, I18n.tr("Close preview", "attachment preview"))
                onExited: pane.hideTip(closeBtn)
            }
        }

        RowLayout {
            id: toolsRow

            visible: pane.showTools
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            spacing: Theme.spacingXS

            DankActionButton {
                id: pdfPrevBtn
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 1
                buttonSize: 26
                iconSize: 15
                iconName: "chevron_left"
                enabled: (pane.pageView?.currentPage ?? 0) > 0
                onClicked: pane.pageView?.stepPage(-1)
                onEntered: pane.showTip(pdfPrevBtn, I18n.tr("Previous page", "attachment preview"))
                onExited: pane.hideTip(pdfPrevBtn)
            }

            StyledText {
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 0
                text: `${(pane.pageView?.currentPage ?? 0) + 1}/${pane.pageView?.pageCount ?? 1}`
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }

            DankActionButton {
                id: pdfNextBtn
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 1
                buttonSize: 26
                iconSize: 15
                iconName: "chevron_right"
                enabled: (pane.pageView?.currentPage ?? 0) < (pane.pageView?.pageCount ?? 1) - 1
                onClicked: pane.pageView?.stepPage(1)
                onEntered: pane.showTip(pdfNextBtn, I18n.tr("Next page", "attachment preview"))
                onExited: pane.hideTip(pdfNextBtn)
            }

            DankActionButton {
                id: pdfZoomOutBtn
                visible: pane.effectiveKind === "pdf" && pane.width >= 320
                buttonSize: 26
                iconSize: 15
                iconName: "zoom_out"
                enabled: PreviewView.canZoom(pane.zoom, -1)
                onClicked: pane.zoom = PreviewView.steppedZoom(pane.zoom, -1)
                onEntered: pane.showTip(pdfZoomOutBtn, I18n.tr("Zoom out", "attachment preview"))
                onExited: pane.hideTip(pdfZoomOutBtn)
            }

            DankActionButton {
                id: pdfZoomInBtn
                visible: pane.effectiveKind === "pdf" && pane.width >= 320
                buttonSize: 26
                iconSize: 15
                iconName: "zoom_in"
                enabled: PreviewView.canZoom(pane.zoom, 1)
                onClicked: pane.zoom = PreviewView.steppedZoom(pane.zoom, 1)
                onEntered: pane.showTip(pdfZoomInBtn, I18n.tr("Zoom in", "attachment preview"))
                onExited: pane.hideTip(pdfZoomInBtn)
            }

            Item {
                Layout.fillWidth: true
            }

            DankActionButton {
                id: clearSelBtn
                visible: pane.hasSelection
                buttonSize: 26
                iconSize: 15
                iconName: "deselect"
                onClicked: pane.clearSelection()
                onEntered: pane.showTip(clearSelBtn, I18n.tr("Clear selection", "context menu"))
                onExited: pane.hideTip(clearSelBtn)
            }

            DankActionButton {
                id: copyImgBtn
                visible: pane.canCopyImage
                buttonSize: 26
                iconSize: 15
                iconName: "content_copy"
                onClicked: pane.copyCurrentImage()
                onEntered: pane.showTip(copyImgBtn, I18n.tr("Copy image", "context menu"))
                onExited: pane.hideTip(copyImgBtn)
            }

            DankActionButton {
                id: selectAllBtn
                visible: pane.canCopyText
                buttonSize: 26
                iconSize: 15
                iconName: "select_all"
                onClicked: pane.selectAll()
                onEntered: pane.showTip(selectAllBtn, I18n.tr("Select all", "attachment preview"))
                onExited: pane.hideTip(selectAllBtn)
            }

            DankActionButton {
                id: copyAllBtn
                visible: pane.canCopyText
                buttonSize: 26
                iconSize: 15
                iconName: "content_copy"
                onClicked: pane.copyAllText()
                onEntered: pane.showTip(copyAllBtn, I18n.tr("Copy all text", "attachment preview"))
                onExited: pane.hideTip(copyAllBtn)
            }

            DankActionButton {
                id: outlineBtn
                visible: pane.hasOutline
                buttonSize: 26
                iconSize: 15
                iconName: "toc"
                iconColor: pane.outlineOpen ? Theme.primary : Theme.surfaceText
                onClicked: pane.outlineOpen = !pane.outlineOpen
                onEntered: pane.showTip(outlineBtn, I18n.tr("Toggle outline", "attachment preview"))
                onExited: pane.hideTip(outlineBtn)
            }

            DankActionButton {
                id: srcBtn
                visible: pane.canToggleSource
                buttonSize: 26
                iconSize: 15
                iconName: pane.sourceMode ? "article" : "code"
                onClicked: pane.sourceMode = !pane.sourceMode
                onEntered: pane.showTip(srcBtn, pane.sourceMode ? I18n.tr("Show rendered view", "attachment preview") : I18n.tr("Show source", "attachment preview"))
                onExited: pane.hideTip(srcBtn)
            }

            DankActionButton {
                id: searchBtn
                visible: pane.canSearch
                buttonSize: 26
                iconSize: 15
                iconName: "search"
                iconColor: pane.findOpen ? Theme.primary : Theme.surfaceText
                onClicked: pane.findOpen ? pane.closeFind() : pane.openFind()
                onEntered: pane.showTip(searchBtn, I18n.tr("Find in preview", "attachment preview"))
                onExited: pane.hideTip(searchBtn)
            }
        }

        PreviewFindBar {
            id: findBar

            visible: pane.findOpen && pane.canSearch
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? implicitHeight : 0
            compact: true
            query: pane.findQuery
            matchCount: pane.activeMatchCount
            matchIndex: pane.activeMatchIndex
            tooltipHost: pane.tooltipHost
            onQueryEdited: text => pane.findQuery = text
            onStepRequested: delta => pane.stepSearch(delta)
            onCloseRequested: pane.closeFind()
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Theme.outlineLight
        }

        Item {
            id: stage

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Column {
                anchors.centerIn: parent
                visible: pane.fetching
                spacing: Theme.spacingS

                DankSpinner {
                    anchors.horizontalCenter: parent.horizontalCenter
                    running: pane.fetching
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.tr("Loading preview…", "attachment preview")
                    color: Theme.surfaceTextMedium
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            Image {
                id: staticImage

                anchors.fill: parent
                source: visible && pane.cachedPath !== "" ? Paths.toFileUrl(pane.cachedPath) : ""
                visible: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "image" && !pane.animatedImage
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                autoTransform: true
                smooth: true
            }

            AnimatedImage {
                id: animImage

                anchors.fill: parent
                source: visible && pane.cachedPath !== "" ? Paths.toFileUrl(pane.cachedPath) : ""
                visible: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "image" && pane.animatedImage
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                playing: visible && !pane.largeViewOpen
                smooth: true
            }

            MouseArea {
                anchors.fill: parent
                visible: pane.canCopyImage
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: mouse => {
                    pane.forceActiveFocus();
                    if (mouse.button === Qt.RightButton) {
                        pane.openImageContextMenu(stage, mouse.x, mouse.y);
                        mouse.accepted = true;
                    }
                }
            }

            PreviewContent {
                id: previewContent

                anchors.fill: parent
                visible: !pane.fetching && pane.fetchError === "" && pane.effectiveKind !== "" && pane.effectiveKind !== "image"
                path: (!pane.fetching && pane.fetchError === "") ? pane.cachedPath : ""
                mime: pane.mime
                name: pane.name
                kind: (!pane.fetching && pane.fetchError === "") ? pane.effectiveKind : ""
                revision: pane.revision
                zoom: pane.zoom
                outlineOpen: pane.outlineOpen
                findQuery: pane.findQuery
                mediaVolume: pane.mediaVolume
                mediaMuted: pane.mediaMuted
                autoPlay: !pane.largeViewOpen
                activeForShortcuts: pane.visible && !pane.largeViewOpen
                tooltipHost: pane.tooltipHost
                onMediaVolumeEdited: v => pane.mediaVolume = v
                onMediaMutedEdited: m => pane.mediaMuted = m
                onCopiedNotice: msg => pane.copiedNotice(msg)
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - Theme.spacingL * 2
                visible: !pane.fetching && pane.errorMessage !== ""
                spacing: Theme.spacingM

                StyledText {
                    width: parent.width
                    text: pane.errorMessage
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }

                DankButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: pane.attachment !== null
                    text: I18n.tr("Open with app", "attachment preview")
                    iconName: "open_in_new"
                    onClicked: pane.openExternalRequested()
                }
            }
        }
    }
}
