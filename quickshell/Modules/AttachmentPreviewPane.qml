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

    readonly property string name: attachment?.filename ?? ""
    readonly property string mime: resolvedMime !== "" ? resolvedMime : (attachment?.mimeType ?? "")
    readonly property string kind: cachedPath !== "" ? PreviewView.kindFor(mime, name) : ""
    readonly property bool animatedImage: kind === "image" && PreviewView.isAnimatedImage(mime, name)
    readonly property string effectiveKind: (sourceMode && (kind === "document" || kind === "table")) ? "text" : kind

    readonly property var pageView: pdfLoader.item
    readonly property var mediaView: mediaLoader.item
    readonly property var textView: textLoader.item
    readonly property var docView: docLoader.item
    readonly property var tableView: tableLoader.item
    readonly property var slidesView: slidesLoader.item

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
    readonly property bool showTools: !fetching && fetchError === "" && cachedPath !== "" && (effectiveKind === "pdf" || hasOutline || canToggleSource || canSearch)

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
                || (effectiveKind === "pdf" && (pdfLoader.status === Loader.Error || pageView?.failed))
                || ((effectiveKind === "video" || effectiveKind === "audio") && (mediaLoader.status === Loader.Error || mediaView?.failed)))
            return I18n.tr("Could not preview this file", "attachment preview");
        return "";
    }

    signal expandRequested()
    signal openExternalRequested()
    signal saveRequested()
    signal stepAttachmentRequested(int delta)
    signal closeRequested()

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
        findField.forceActiveFocus();
        findField.selectAll();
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
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 1
                buttonSize: 26
                iconSize: 15
                iconName: "chevron_left"
                enabled: (pane.pageView?.currentPage ?? 0) > 0
                onClicked: pane.pageView?.stepPage(-1)
            }

            StyledText {
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 0
                text: `${(pane.pageView?.currentPage ?? 0) + 1}/${pane.pageView?.pageCount ?? 1}`
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }

            DankActionButton {
                visible: pane.effectiveKind === "pdf" && (pane.pageView?.pageCount ?? 0) > 1
                buttonSize: 26
                iconSize: 15
                iconName: "chevron_right"
                enabled: (pane.pageView?.currentPage ?? 0) < (pane.pageView?.pageCount ?? 1) - 1
                onClicked: pane.pageView?.stepPage(1)
            }

            DankActionButton {
                visible: pane.effectiveKind === "pdf" && pane.width >= 320
                buttonSize: 26
                iconSize: 15
                iconName: "zoom_out"
                enabled: pane.zoom > 0.5
                onClicked: pane.zoom = PreviewView.steppedZoom(pane.zoom, -1)
            }

            DankActionButton {
                visible: pane.effectiveKind === "pdf" && pane.width >= 320
                buttonSize: 26
                iconSize: 15
                iconName: "zoom_in"
                enabled: pane.zoom < 4
                onClicked: pane.zoom = PreviewView.steppedZoom(pane.zoom, 1)
            }

            Item {
                Layout.fillWidth: true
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

        Rectangle {
            id: findBar

            visible: pane.findOpen && pane.canSearch
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 32 : 0
            radius: Theme.cornerRadiusSmall
            color: Theme.surfaceContainer

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.spacingS
                anchors.rightMargin: Theme.spacingXS
                spacing: Theme.spacingXS

                DankIcon {
                    name: "search"
                    size: Theme.iconSizeSmall
                    color: Theme.surfaceVariantText
                }

                TextInput {
                    id: findField

                    Layout.fillWidth: true
                    text: pane.findQuery
                    color: Theme.surfaceText
                    selectionColor: Theme.primarySelected
                    selectedTextColor: Theme.surfaceText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: pane.findQuery = text
                    Keys.onReturnPressed: event => {
                        pane.stepSearch((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                        event.accepted = true;
                    }
                    Keys.onEscapePressed: event => {
                        pane.closeFind();
                        event.accepted = true;
                    }
                }

                StyledText {
                    visible: pane.findQuery !== ""
                    text: pane.activeMatchCount > 0 ? `${Math.max(0, pane.activeMatchIndex) + 1}/${pane.activeMatchCount}` : "0"
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                }

                DankActionButton {
                    buttonSize: 24
                    iconSize: 15
                    iconName: "keyboard_arrow_up"
                    enabled: pane.activeMatchCount > 0
                    onClicked: pane.stepSearch(-1)
                }

                DankActionButton {
                    buttonSize: 24
                    iconSize: 15
                    iconName: "keyboard_arrow_down"
                    enabled: pane.activeMatchCount > 0
                    onClicked: pane.stepSearch(1)
                }

                DankActionButton {
                    buttonSize: 24
                    iconSize: 15
                    iconName: "close"
                    onClicked: pane.closeFind()
                }
            }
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

            Loader {
                id: pdfLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "pdf" && pane.cachedPath !== "" && PdfService.available
                source: active ? "PreviewPdf.qml" : ""
                onLoaded: {
                    item.source = Qt.binding(() => Paths.toFileUrl(pane.cachedPath));
                    item.zoom = Qt.binding(() => pane.zoom);
                    item.outlineOpen = Qt.binding(() => pane.outlineOpen);
                    item.searchQuery = Qt.binding(() => pane.findQuery);
                }
            }

            Loader {
                id: mediaLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && (pane.effectiveKind === "video" || pane.effectiveKind === "audio") && pane.cachedPath !== "" && MediaService.available
                source: active ? "PreviewMedia.qml" : ""
                onLoaded: {
                    item.autoPlay = Qt.binding(() => !pane.largeViewOpen);
                    item.source = Qt.binding(() => Paths.toFileUrl(pane.cachedPath));
                    item.isAudio = Qt.binding(() => pane.effectiveKind === "audio");
                    item.title = Qt.binding(() => pane.name);
                    item.volume = Qt.binding(() => pane.mediaVolume);
                    item.muted = Qt.binding(() => pane.mediaMuted);
                    item.volumeEdited.connect(v => pane.mediaVolume = v);
                    item.mutedEdited.connect(m => pane.mediaMuted = m);
                }
            }

            Loader {
                id: textLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "text" && pane.cachedPath !== ""
                source: active ? "PreviewText.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => pane.cachedPath);
                    item.fileName = Qt.binding(() => pane.name);
                    item.searchQuery = Qt.binding(() => pane.findQuery);
                }
            }

            Loader {
                id: docLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "document" && pane.cachedPath !== ""
                source: active ? "PreviewDocument.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => pane.cachedPath);
                    item.mime = Qt.binding(() => pane.mime);
                    item.outlineOpen = Qt.binding(() => pane.outlineOpen);
                }
            }

            Loader {
                id: tableLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "table" && pane.cachedPath !== ""
                source: active ? "PreviewTable.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => pane.cachedPath);
                    item.mime = Qt.binding(() => pane.mime);
                }
            }

            Loader {
                id: slidesLoader

                anchors.fill: parent
                active: !pane.fetching && pane.fetchError === "" && pane.effectiveKind === "slides" && pane.cachedPath !== ""
                source: active ? "PreviewSlides.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => pane.cachedPath);
                    item.mime = Qt.binding(() => pane.mime);
                    item.outlineOpen = Qt.binding(() => pane.outlineOpen);
                }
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
