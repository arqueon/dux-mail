pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

FocusScope {
    id: overlay

    property bool open: false
    property var attachment: null
    property string cachedPath: ""
    property string resolvedMime: ""
    property int attachmentIndex: 0
    property int attachmentCount: 0
    property var tooltipHost: null

    property real zoom: 1
    property real angle: 0
    property real panX: 0
    property real panY: 0
    property bool sourceMode: false
    property bool outlineOpen: false
    property bool findOpen: false
    property string findQuery: ""
    property real mediaVolume: 0.8
    property bool mediaMuted: false
    property int revision: 0
    property string toastText: ""

    Timer {
        id: ovToastTimer
        interval: 2200
        repeat: false
        onTriggered: overlay.toastText = ""
    }

    function showOverlayToast(msg) {
        if (!msg || String(msg).trim() === "")
            return;
        toastText = String(msg).trim();
        ovToastTimer.restart();
        copiedNotice(toastText);
    }

    readonly property string name: attachment?.filename ?? ""
    readonly property string mime: resolvedMime !== "" ? resolvedMime : (attachment?.mimeType ?? "")
    readonly property string kind: open && cachedPath !== "" ? PreviewView.kindFor(mime, name) : ""
    readonly property bool animatedImage: kind === "image" && PreviewView.isAnimatedImage(mime, name)
    readonly property string effectiveKind: (sourceMode && (kind === "document" || kind === "table")) ? "text" : kind
    readonly property bool turned: PreviewView.normalizeAngle(angle) % 180 !== 0
    readonly property real devicePixelRatio: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
    readonly property int rasterBucket: Math.min(4, Math.max(1, Math.ceil(zoom)))

    readonly property var pageView: previewContent.pageView
    readonly property var mediaView: previewContent.mediaView
    readonly property var textView: previewContent.textView
    readonly property var docView: previewContent.docView
    readonly property var tableView: previewContent.tableView
    readonly property var slidesView: previewContent.slidesView
    readonly property bool canCopyText: open && previewContent.canCopyText
    readonly property bool canCopyImage: open && effectiveKind === "image" && cachedPath !== "" && errorMessage === ""
    readonly property bool hasSelection: open && previewContent.hasSelection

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

    readonly property string errorMessage: {
        if (effectiveKind === "pdf" && PdfService.unavailable)
            return I18n.tr("PDF preview requires Qt PDF support", "attachment preview");
        if ((effectiveKind === "video" || effectiveKind === "audio") && MediaService.unavailable)
            return I18n.tr("Media preview requires Qt Multimedia support", "attachment preview");
        if ((effectiveKind === "image" && !animatedImage && picture.status === Image.Error)
                || (effectiveKind === "image" && animatedImage && animatedPicture.status === AnimatedImage.Error)
                || (effectiveKind === "pdf" && previewContent.pdfFailed)
                || ((effectiveKind === "video" || effectiveKind === "audio") && previewContent.mediaFailed))
            return I18n.tr("Could not preview this file", "attachment preview");
        return "";
    }

    signal closed()
    signal openExternalRequested()
    signal saveRequested()
    signal stepAttachmentRequested(int delta)
    signal copiedNotice(string message)

    visible: open
    opacity: open ? 1 : 0
    z: 950
    focus: open

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.shortDuration
        }
    }

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    function present() {
        if (cachedPath === "" || PreviewView.kindFor(mime, name) === "")
            return;
        reset();
        sourceMode = false;
        findOpen = false;
        findQuery = "";
        open = true;
        const k = PreviewView.kindFor(mime, name);
        if (k === "pdf")
            PdfService.ensureProbed();
        else if (k === "video" || k === "audio")
            MediaService.ensureProbed();
        else if (k === "text")
            SyntaxService.ensureProbed();
        forceActiveFocus();
    }

    function dismiss() {
        if (!open)
            return;
        if (mediaView)
            mediaView.stopPlayback();
        open = false;
        sourceMode = false;
        findOpen = false;
        findQuery = "";
        closed();
    }

    function reset() {
        zoom = 1;
        angle = 0;
        panX = 0;
        panY = 0;
    }

    function panLimitX() {
        return PreviewView.panLimit(stage.width, stage.height, zoom, angle);
    }

    function panLimitY() {
        return PreviewView.panLimit(stage.height, stage.width, zoom, angle);
    }

    function panTo(x, y) {
        panX = PreviewView.clampPan(x, panLimitX());
        panY = PreviewView.clampPan(y, panLimitY());
    }

    function zoomBy(direction) {
        zoom = PreviewView.steppedZoom(zoom, direction);
        panTo(panX, panY);
    }

    function rotateBy(step) {
        angle = PreviewView.normalizeAngle(angle + step);
        panTo(panX, panY);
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
        overlay.forceActiveFocus();
    }

    readonly property var scrollView: {
        switch (effectiveKind) {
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

    function copyCurrentImage() {
        if (!canCopyImage)
            return;
        DankMailService.copyImage(cachedPath, resp => {
            if (resp && resp.error)
                overlay.showOverlayToast(I18n.tr("Could not copy image: %1", "attachment preview").arg(String(resp.error)));
            else
                overlay.showOverlayToast(I18n.tr("Image copied", "attachment preview"));
        });
    }

    function openImageContextMenu(targetItem, mx, my) {
        if (!canCopyImage)
            return;
        ovImageCtxMenu.openAt(targetItem, mx, my, [
            {
                "label": I18n.tr("Copy image", "context menu"),
                "icon": "image",
                "shortcut": "Ctrl+C",
                "action": () => overlay.copyCurrentImage()
            },
            { "separator": true },
            {
                "label": I18n.tr("Open with app", "attachment preview"),
                "icon": "open_in_new",
                "action": () => overlay.openExternalRequested()
            },
            {
                "label": I18n.tr("Save as…", "attachment preview"),
                "icon": "download",
                "action": () => overlay.saveRequested()
            }
        ]);
    }

    onCachedPathChanged: {
        if (open) {
            reset();
            sourceMode = false;
            findOpen = false;
            findQuery = "";
        }
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;

        if (ctrl && event.key === Qt.Key_A && canCopyText) {
            previewContent.selectAll();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_C && canCopyText) {
            previewContent.copySelectionOrAll();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_C && canCopyImage) {
            copyCurrentImage();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_F && canSearch) {
            openFind();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_O) {
            openExternalRequested();
            event.accepted = true;
            return;
        }
        if (ctrl && shift && event.key === Qt.Key_S && canToggleSource) {
            sourceMode = !sourceMode;
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_Tab && effectiveKind === "table" && tableView) {
            tableView.stepSheet(shift ? -1 : 1);
            event.accepted = true;
            return;
        }

        switch (event.key) {
        case Qt.Key_Escape:
            if (findOpen)
                closeFind();
            else if (hasSelection)
                previewContent.clearSelection();
            else
                dismiss();
            break;
        case Qt.Key_F4:
            dismiss();
            break;
        case Qt.Key_Space:
            if (effectiveKind === "video" || effectiveKind === "audio")
                mediaView?.togglePlay();
            else
                dismiss();
            break;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            if (effectiveKind === "image" || effectiveKind === "pdf")
                zoomBy(1);
            else
                return;
            break;
        case Qt.Key_Minus:
            if (effectiveKind === "image" || effectiveKind === "pdf")
                zoomBy(-1);
            else
                return;
            break;
        case Qt.Key_0:
            if (effectiveKind === "image" || effectiveKind === "pdf")
                reset();
            else
                return;
            break;
        case Qt.Key_R:
            if (effectiveKind === "image" || effectiveKind === "pdf")
                rotateBy(shift ? -90 : 90);
            else
                return;
            break;
        case Qt.Key_M:
            if (effectiveKind === "video" || effectiveKind === "audio")
                mediaMuted = !mediaMuted;
            else
                return;
            break;
        case Qt.Key_K:
            if (effectiveKind === "video" || effectiveKind === "audio")
                mediaView?.togglePlay();
            else
                return;
            break;
        case Qt.Key_PageUp:
            if (effectiveKind === "pdf")
                pageView?.stepPage(-1);
            else if (effectiveKind === "slides")
                slidesView?.stepSlide(-1);
            else if (effectiveKind === "document")
                docView?.scrollPage(-1);
            else if (effectiveKind === "text")
                textView?.scrollPage(-1);
            else if (effectiveKind === "table")
                tableView?.scrollPage(-1);
            else
                return;
            break;
        case Qt.Key_PageDown:
            if (effectiveKind === "pdf")
                pageView?.stepPage(1);
            else if (effectiveKind === "slides")
                slidesView?.stepSlide(1);
            else if (effectiveKind === "document")
                docView?.scrollPage(1);
            else if (effectiveKind === "text")
                textView?.scrollPage(1);
            else if (effectiveKind === "table")
                tableView?.scrollPage(1);
            else
                return;
            break;
        case Qt.Key_Home:
            if (effectiveKind === "pdf")
                pageView?.firstPage();
            else if (effectiveKind === "slides")
                slidesView?.goToSlide(0);
            else
                return;
            break;
        case Qt.Key_End:
            if (effectiveKind === "pdf")
                pageView?.lastPage();
            else if (effectiveKind === "slides" && slidesView)
                slidesView.goToSlide(slidesView.slideCount - 1);
            else
                return;
            break;
        case Qt.Key_Left:
            if (alt && attachmentCount > 1)
                stepAttachmentRequested(-1);
            else if (effectiveKind === "image")
                panTo(panX + 48, panY);
            else if (effectiveKind === "slides")
                slidesView?.stepSlide(-1);
            else if (effectiveKind === "video" || effectiveKind === "audio")
                mediaView?.seekBy(-5000);
            else if (attachmentCount > 1)
                stepAttachmentRequested(-1);
            else
                return;
            break;
        case Qt.Key_Right:
            if (alt && attachmentCount > 1)
                stepAttachmentRequested(1);
            else if (effectiveKind === "image")
                panTo(panX - 48, panY);
            else if (effectiveKind === "slides")
                slidesView?.stepSlide(1);
            else if (effectiveKind === "video" || effectiveKind === "audio")
                mediaView?.seekBy(5000);
            else if (attachmentCount > 1)
                stepAttachmentRequested(1);
            else
                return;
            break;
        case Qt.Key_Up:
            if (alt && effectiveKind === "document")
                docView?.stepSection(-1);
            else if (effectiveKind === "image")
                panTo(panX, panY + 48);
            else if (scrollView)
                scrollView.scrollStep(-1);
            else
                return;
            break;
        case Qt.Key_Down:
            if (alt && effectiveKind === "document")
                docView?.stepSection(1);
            else if (effectiveKind === "image")
                panTo(panX, panY - 48);
            else if (scrollView)
                scrollView.scrollStep(1);
            else
                return;
            break;
        default:
            return;
        }
        event.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.65)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: overlay.dismiss()
    }

    StyledRect {
        id: card

        anchors.fill: parent
        anchors.margins: Theme.spacingXL
        radius: Theme.cornerRadiusLarge
        color: Theme.surfaceContainerLow
        border.width: 1
        border.color: Theme.outlineVariant

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        RowLayout {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.spacingM
            height: 36
            spacing: Theme.spacingXS

            DankActionButton {
                id: ovPrevBtn
                visible: overlay.attachmentCount > 1
                buttonSize: 32
                iconSize: 18
                iconName: "chevron_left"
                onClicked: overlay.stepAttachmentRequested(-1)
                onEntered: overlay.showTip(ovPrevBtn, I18n.tr("Previous attachment", "attachment preview"))
                onExited: overlay.hideTip(ovPrevBtn)
            }

            DankActionButton {
                id: ovNextBtn
                visible: overlay.attachmentCount > 1
                buttonSize: 32
                iconSize: 18
                iconName: "chevron_right"
                onClicked: overlay.stepAttachmentRequested(1)
                onEntered: overlay.showTip(ovNextBtn, I18n.tr("Next attachment", "attachment preview"))
                onExited: overlay.hideTip(ovNextBtn)
            }

            StyledText {
                Layout.fillWidth: true
                text: overlay.name
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Medium
                elide: Text.ElideMiddle
            }

            DankActionButton {
                id: ovClearSelBtn
                visible: overlay.hasSelection
                buttonSize: 32
                iconSize: 18
                iconName: "deselect"
                onClicked: previewContent.clearSelection()
                onEntered: overlay.showTip(ovClearSelBtn, I18n.tr("Clear selection", "context menu"))
                onExited: overlay.hideTip(ovClearSelBtn)
            }

            DankActionButton {
                id: ovCopyImgBtn
                visible: overlay.canCopyImage
                buttonSize: 32
                iconSize: 18
                iconName: "content_copy"
                onClicked: overlay.copyCurrentImage()
                onEntered: overlay.showTip(ovCopyImgBtn, I18n.tr("Copy image", "context menu"))
                onExited: overlay.hideTip(ovCopyImgBtn)
            }

            DankActionButton {
                id: ovSelectAllBtn
                visible: overlay.canCopyText
                buttonSize: 32
                iconSize: 18
                iconName: "select_all"
                onClicked: previewContent.selectAll()
                onEntered: overlay.showTip(ovSelectAllBtn, I18n.tr("Select all", "attachment preview"))
                onExited: overlay.hideTip(ovSelectAllBtn)
            }

            DankActionButton {
                id: ovCopyAllBtn
                visible: overlay.canCopyText
                buttonSize: 32
                iconSize: 18
                iconName: "content_copy"
                onClicked: previewContent.copyAllText()
                onEntered: overlay.showTip(ovCopyAllBtn, I18n.tr("Copy all text", "attachment preview"))
                onExited: overlay.hideTip(ovCopyAllBtn)
            }

            DankActionButton {
                id: ovOutlineBtn
                visible: overlay.hasOutline
                buttonSize: 32
                iconSize: 18
                iconName: "toc"
                iconColor: overlay.outlineOpen ? Theme.primary : Theme.surfaceText
                onClicked: overlay.outlineOpen = !overlay.outlineOpen
                onEntered: overlay.showTip(ovOutlineBtn, I18n.tr("Toggle outline", "attachment preview"))
                onExited: overlay.hideTip(ovOutlineBtn)
            }

            DankActionButton {
                id: ovSourceBtn
                visible: overlay.canToggleSource
                buttonSize: 32
                iconSize: 18
                iconName: overlay.sourceMode ? "article" : "code"
                onClicked: overlay.sourceMode = !overlay.sourceMode
                onEntered: overlay.showTip(ovSourceBtn, overlay.sourceMode ? I18n.tr("Show rendered view", "attachment preview") : I18n.tr("Show source", "attachment preview"))
                onExited: overlay.hideTip(ovSourceBtn)
            }

            DankActionButton {
                id: ovSearchBtn
                visible: overlay.canSearch
                buttonSize: 32
                iconSize: 18
                iconName: "search"
                iconColor: overlay.findOpen ? Theme.primary : Theme.surfaceText
                onClicked: overlay.findOpen ? overlay.closeFind() : overlay.openFind()
                onEntered: overlay.showTip(ovSearchBtn, I18n.tr("Find in preview", "attachment preview"))
                onExited: overlay.hideTip(ovSearchBtn)
            }

            DankActionButton {
                id: ovOpenBtn
                buttonSize: 32
                iconSize: 18
                iconName: "open_in_new"
                onClicked: overlay.openExternalRequested()
                onEntered: overlay.showTip(ovOpenBtn, I18n.tr("Open with app", "attachment preview"))
                onExited: overlay.hideTip(ovOpenBtn)
            }

            DankActionButton {
                id: ovSaveBtn
                buttonSize: 32
                iconSize: 18
                iconName: "download"
                onClicked: overlay.saveRequested()
                onEntered: overlay.showTip(ovSaveBtn, I18n.tr("Save as…", "attachment preview"))
                onExited: overlay.hideTip(ovSaveBtn)
            }

            DankActionButton {
                id: ovCloseBtn
                buttonSize: 32
                iconSize: 18
                iconName: "close"
                onClicked: overlay.dismiss()
                onEntered: overlay.showTip(ovCloseBtn, I18n.tr("Close preview", "attachment preview"))
                onExited: overlay.hideTip(ovCloseBtn)
            }
        }

        PreviewFindBar {
            id: findBar

            visible: overlay.findOpen && overlay.canSearch
            anchors.top: header.bottom
            anchors.topMargin: Theme.spacingXS
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            height: visible ? implicitHeight : 0
            compact: false
            query: overlay.findQuery
            matchCount: overlay.activeMatchCount
            matchIndex: overlay.activeMatchIndex
            tooltipHost: overlay.tooltipHost
            onQueryEdited: text => overlay.findQuery = text
            onStepRequested: delta => overlay.stepSearch(delta)
            onCloseRequested: overlay.closeFind()
        }

        Item {
            id: stage

            anchors.top: findBar.visible ? findBar.bottom : header.bottom
            anchors.bottom: controls.visible ? controls.top : parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.spacingM
            clip: true

            Image {
                id: picture

                anchors.fill: parent
                anchors.margins: Theme.spacingS
                source: visible && overlay.cachedPath !== "" ? Paths.toFileUrl(overlay.cachedPath) : ""
                sourceSize.width: Math.max(1, Math.ceil(width * overlay.devicePixelRatio * overlay.rasterBucket))
                sourceSize.height: Math.max(1, Math.ceil(height * overlay.devicePixelRatio * overlay.rasterBucket))
                visible: overlay.effectiveKind === "image" && !overlay.animatedImage
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                autoTransform: true
                smooth: true
                scale: overlay.zoom
                rotation: overlay.angle

                transform: Translate {
                    x: overlay.panX
                    y: overlay.panY
                }
            }

            AnimatedImage {
                id: animatedPicture

                anchors.fill: parent
                anchors.margins: Theme.spacingS
                source: visible && overlay.cachedPath !== "" ? Paths.toFileUrl(overlay.cachedPath) : ""
                visible: overlay.effectiveKind === "image" && overlay.animatedImage
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                playing: visible && overlay.open
                smooth: true
                scale: overlay.zoom
                rotation: overlay.angle

                transform: Translate {
                    x: overlay.panX
                    y: overlay.panY
                }
            }

            PreviewContent {
                id: previewContent

                anchors.fill: parent
                visible: overlay.open && overlay.effectiveKind !== "" && overlay.effectiveKind !== "image"
                path: overlay.open ? overlay.cachedPath : ""
                mime: overlay.mime
                name: overlay.name
                kind: overlay.open ? overlay.effectiveKind : ""
                revision: overlay.revision
                zoom: overlay.zoom
                angle: overlay.angle
                outlineOpen: overlay.outlineOpen
                findQuery: overlay.findQuery
                mediaVolume: overlay.mediaVolume
                mediaMuted: overlay.mediaMuted
                autoPlay: overlay.open
                activeForShortcuts: overlay.open
                tooltipHost: overlay.tooltipHost
                onMediaVolumeEdited: v => overlay.mediaVolume = v
                onMediaMutedEdited: m => overlay.mediaMuted = m
                onCopiedNotice: msg => overlay.showOverlayToast(msg)
            }

            MouseArea {
                anchors.fill: parent
                enabled: overlay.effectiveKind === "image" && (overlay.zoom > 1 || overlay.turned)
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                acceptedButtons: Qt.LeftButton

                property real originX: 0
                property real originY: 0
                property real startX: 0
                property real startY: 0

                onPressed: mouse => {
                    originX = mouse.x;
                    originY = mouse.y;
                    startX = overlay.panX;
                    startY = overlay.panY;
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    overlay.panTo(startX + mouse.x - originX, startY + mouse.y - originY);
                }
            }

            MouseArea {
                anchors.fill: parent
                visible: overlay.canCopyImage
                acceptedButtons: Qt.RightButton
                onPressed: mouse => {
                    overlay.openImageContextMenu(stage, mouse.x, mouse.y);
                    mouse.accepted = true;
                }
            }

            WheelHandler {
                enabled: overlay.effectiveKind === "image"
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                    if (delta !== 0)
                        overlay.zoomBy(delta > 0 ? 1 : -1);
                }
            }

            StyledText {
                anchors.centerIn: parent
                width: parent.width - Theme.spacingXL * 2
                visible: overlay.errorMessage !== ""
                text: overlay.errorMessage
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeMedium
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
        }

        RowLayout {
            id: controls

            visible: overlay.effectiveKind === "image" || overlay.effectiveKind === "pdf"
            enabled: overlay.effectiveKind !== "pdf" || overlay.pageView?.ready === true
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottomMargin: Theme.spacingM
            spacing: Theme.spacingXS

            DankActionButton {
                id: ovFirstPageBtn
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "first_page"
                enabled: (overlay.pageView?.currentPage ?? 0) > 0
                onClicked: overlay.pageView?.firstPage()
                onEntered: overlay.showTip(ovFirstPageBtn, I18n.tr("First page", "attachment preview"))
                onExited: overlay.hideTip(ovFirstPageBtn)
            }

            DankActionButton {
                id: ovPrevPageBtn
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "chevron_left"
                enabled: (overlay.pageView?.currentPage ?? 0) > 0
                onClicked: overlay.pageView?.stepPage(-1)
                onEntered: overlay.showTip(ovPrevPageBtn, I18n.tr("Previous page", "attachment preview"))
                onExited: overlay.hideTip(ovPrevPageBtn)
            }

            StyledText {
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 0
                text: `${(overlay.pageView?.currentPage ?? 0) + 1} / ${overlay.pageView?.pageCount ?? 1}`
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }

            DankActionButton {
                id: ovNextPageBtn
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "chevron_right"
                enabled: (overlay.pageView?.currentPage ?? 0) < (overlay.pageView?.pageCount ?? 1) - 1
                onClicked: overlay.pageView?.stepPage(1)
                onEntered: overlay.showTip(ovNextPageBtn, I18n.tr("Next page", "attachment preview"))
                onExited: overlay.hideTip(ovNextPageBtn)
            }

            DankActionButton {
                id: ovLastPageBtn
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "last_page"
                enabled: (overlay.pageView?.currentPage ?? 0) < (overlay.pageView?.pageCount ?? 1) - 1
                onClicked: overlay.pageView?.lastPage()
                onEntered: overlay.showTip(ovLastPageBtn, I18n.tr("Last page", "attachment preview"))
                onExited: overlay.hideTip(ovLastPageBtn)
            }

            DankActionButton {
                id: ovZoomOutBtn
                buttonSize: 30
                iconSize: 16
                iconName: "zoom_out"
                enabled: PreviewView.canZoom(overlay.zoom, -1)
                onClicked: overlay.zoomBy(-1)
                onEntered: overlay.showTip(ovZoomOutBtn, I18n.tr("Zoom out", "attachment preview"))
                onExited: overlay.hideTip(ovZoomOutBtn)
            }

            StyledText {
                Layout.preferredWidth: 48
                text: Math.round(overlay.zoom * 100) + "%"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                horizontalAlignment: Text.AlignHCenter
            }

            DankActionButton {
                id: ovZoomInBtn
                buttonSize: 30
                iconSize: 16
                iconName: "zoom_in"
                enabled: PreviewView.canZoom(overlay.zoom, 1)
                onClicked: overlay.zoomBy(1)
                onEntered: overlay.showTip(ovZoomInBtn, I18n.tr("Zoom in", "attachment preview"))
                onExited: overlay.hideTip(ovZoomInBtn)
            }

            DankActionButton {
                id: ovResetBtn
                buttonSize: 30
                iconSize: 16
                iconName: "restart_alt"
                onClicked: overlay.reset()
                onEntered: overlay.showTip(ovResetBtn, I18n.tr("Reset zoom and rotation", "attachment preview"))
                onExited: overlay.hideTip(ovResetBtn)
            }

            DankActionButton {
                id: ovRotLeftBtn
                buttonSize: 30
                iconSize: 16
                iconName: "rotate_left"
                onClicked: overlay.rotateBy(-90)
                onEntered: overlay.showTip(ovRotLeftBtn, I18n.tr("Rotate left", "attachment preview"))
                onExited: overlay.hideTip(ovRotLeftBtn)
            }

            DankActionButton {
                id: ovRotRightBtn
                buttonSize: 30
                iconSize: 16
                iconName: "rotate_right"
                onClicked: overlay.rotateBy(90)
                onEntered: overlay.showTip(ovRotRightBtn, I18n.tr("Rotate right", "attachment preview"))
                onExited: overlay.hideTip(ovRotRightBtn)
            }
        }

        Shortcut {
            sequences: [StandardKey.Copy]
            enabled: overlay.open && overlay.canCopyImage && !overlay.findOpen
            onActivated: overlay.copyCurrentImage()
        }

        Shortcut {
            sequence: "Escape"
            enabled: overlay.open
            onActivated: {
                if (overlay.findOpen)
                    overlay.closeFind();
                else if (overlay.hasSelection)
                    previewContent.clearSelection();
                else
                    overlay.dismiss();
            }
        }

        DankContextMenu {
            id: ovImageCtxMenu
        }

        StyledRect {
            visible: overlay.toastText !== ""
            anchors.bottom: controls.visible ? controls.top : parent.bottom
            anchors.bottomMargin: Theme.spacingM
            anchors.horizontalCenter: parent.horizontalCenter
            z: 20
            width: ovToastLabel.implicitWidth + Theme.spacingL * 2
            height: 32
            radius: 16
            color: Theme.inverseSurface

            StyledText {
                id: ovToastLabel
                anchors.centerIn: parent
                text: overlay.toastText
                color: Theme.inverseOnSurface
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
            }
        }
    }
}
