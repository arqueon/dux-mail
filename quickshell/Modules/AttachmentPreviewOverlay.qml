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

    readonly property string name: attachment?.filename ?? ""
    readonly property string mime: resolvedMime !== "" ? resolvedMime : (attachment?.mimeType ?? "")
    readonly property string kind: open && cachedPath !== "" ? PreviewView.kindFor(mime, name) : ""
    readonly property bool animatedImage: kind === "image" && PreviewView.isAnimatedImage(mime, name)
    readonly property string effectiveKind: (sourceMode && (kind === "document" || kind === "table")) ? "text" : kind
    readonly property bool turned: PreviewView.normalizeAngle(angle) % 180 !== 0
    readonly property real devicePixelRatio: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
    readonly property int rasterBucket: Math.min(4, Math.max(1, Math.ceil(zoom)))

    readonly property var pageView: pages.item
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

    readonly property string errorMessage: {
        if (effectiveKind === "pdf" && PdfService.unavailable)
            return I18n.tr("PDF preview requires Qt PDF support", "attachment preview");
        if ((effectiveKind === "video" || effectiveKind === "audio") && MediaService.unavailable)
            return I18n.tr("Media preview requires Qt Multimedia support", "attachment preview");
        if ((effectiveKind === "image" && !animatedImage && picture.status === Image.Error)
                || (effectiveKind === "image" && animatedImage && animatedPicture.status === AnimatedImage.Error)
                || (effectiveKind === "pdf" && (pages.status === Loader.Error || pageView?.failed))
                || ((effectiveKind === "video" || effectiveKind === "audio") && (mediaLoader.status === Loader.Error || mediaView?.failed)))
            return I18n.tr("Could not preview this file", "attachment preview");
        return "";
    }

    signal closed()
    signal openExternalRequested()
    signal saveRequested()
    signal stepAttachmentRequested(int delta)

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
        findField.forceActiveFocus();
        findField.selectAll();
    }

    function closeFind() {
        findOpen = false;
        findQuery = "";
        overlay.forceActiveFocus();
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
            else
                return;
            break;
        case Qt.Key_Down:
            if (alt && effectiveKind === "document")
                docView?.stepSection(1);
            else if (effectiveKind === "image")
                panTo(panX, panY - 48);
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

        Rectangle {
            id: findBar

            visible: overlay.findOpen && overlay.canSearch
            anchors.top: header.bottom
            anchors.topMargin: Theme.spacingXS
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            height: visible ? 36 : 0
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
                    text: overlay.findQuery
                    color: Theme.surfaceText
                    selectionColor: Theme.primarySelected
                    selectedTextColor: Theme.surfaceText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: overlay.findQuery = text
                    Keys.onReturnPressed: event => {
                        overlay.stepSearch((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                        event.accepted = true;
                    }
                    Keys.onEscapePressed: event => {
                        overlay.closeFind();
                        event.accepted = true;
                    }
                }

                StyledText {
                    visible: overlay.findQuery !== ""
                    text: overlay.activeMatchCount > 0
                        ? `${Math.max(0, overlay.activeMatchIndex) + 1}/${overlay.activeMatchCount}`
                        : I18n.tr("No matches", "attachment preview")
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                }

                DankActionButton {
                    buttonSize: 28
                    iconSize: 16
                    iconName: "keyboard_arrow_up"
                    enabled: overlay.activeMatchCount > 0
                    onClicked: overlay.stepSearch(-1)
                }

                DankActionButton {
                    buttonSize: 28
                    iconSize: 16
                    iconName: "keyboard_arrow_down"
                    enabled: overlay.activeMatchCount > 0
                    onClicked: overlay.stepSearch(1)
                }

                DankActionButton {
                    buttonSize: 28
                    iconSize: 16
                    iconName: "close"
                    onClicked: overlay.closeFind()
                }
            }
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

            Loader {
                id: pages

                anchors.fill: parent
                active: overlay.open && overlay.effectiveKind === "pdf" && overlay.cachedPath !== "" && PdfService.available
                source: active ? "PreviewPdf.qml" : ""
                onLoaded: {
                    item.source = Qt.binding(() => Paths.toFileUrl(overlay.cachedPath));
                    item.zoom = Qt.binding(() => overlay.zoom);
                    item.angle = Qt.binding(() => overlay.angle);
                    item.outlineOpen = Qt.binding(() => overlay.outlineOpen);
                    item.searchQuery = Qt.binding(() => overlay.findQuery);
                }
            }

            Loader {
                id: mediaLoader

                anchors.fill: parent
                active: overlay.open && (overlay.effectiveKind === "video" || overlay.effectiveKind === "audio") && overlay.cachedPath !== "" && MediaService.available
                source: active ? "PreviewMedia.qml" : ""
                onLoaded: {
                    item.source = Qt.binding(() => Paths.toFileUrl(overlay.cachedPath));
                    item.isAudio = Qt.binding(() => overlay.effectiveKind === "audio");
                    item.title = Qt.binding(() => overlay.name);
                    item.volume = Qt.binding(() => overlay.mediaVolume);
                    item.muted = Qt.binding(() => overlay.mediaMuted);
                    item.volumeEdited.connect(v => overlay.mediaVolume = v);
                    item.mutedEdited.connect(m => overlay.mediaMuted = m);
                }
            }

            Loader {
                id: textLoader

                anchors.fill: parent
                active: overlay.open && overlay.effectiveKind === "text" && overlay.cachedPath !== ""
                source: active ? "PreviewText.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => overlay.cachedPath);
                    item.fileName = Qt.binding(() => overlay.name);
                    item.searchQuery = Qt.binding(() => overlay.findQuery);
                }
            }

            Loader {
                id: docLoader

                anchors.fill: parent
                active: overlay.open && overlay.effectiveKind === "document" && overlay.cachedPath !== ""
                source: active ? "PreviewDocument.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => overlay.cachedPath);
                    item.mime = Qt.binding(() => overlay.mime);
                    item.outlineOpen = Qt.binding(() => overlay.outlineOpen);
                }
            }

            Loader {
                id: tableLoader

                anchors.fill: parent
                active: overlay.open && overlay.effectiveKind === "table" && overlay.cachedPath !== ""
                source: active ? "PreviewTable.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => overlay.cachedPath);
                    item.mime = Qt.binding(() => overlay.mime);
                }
            }

            Loader {
                id: slidesLoader

                anchors.fill: parent
                active: overlay.open && overlay.effectiveKind === "slides" && overlay.cachedPath !== ""
                source: active ? "PreviewSlides.qml" : ""
                onLoaded: {
                    item.path = Qt.binding(() => overlay.cachedPath);
                    item.mime = Qt.binding(() => overlay.mime);
                    item.outlineOpen = Qt.binding(() => overlay.outlineOpen);
                }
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
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "first_page"
                enabled: (overlay.pageView?.currentPage ?? 0) > 0
                onClicked: overlay.pageView?.firstPage()
            }

            DankActionButton {
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "chevron_left"
                enabled: (overlay.pageView?.currentPage ?? 0) > 0
                onClicked: overlay.pageView?.stepPage(-1)
            }

            StyledText {
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 0
                text: `${(overlay.pageView?.currentPage ?? 0) + 1} / ${overlay.pageView?.pageCount ?? 1}`
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }

            DankActionButton {
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "chevron_right"
                enabled: (overlay.pageView?.currentPage ?? 0) < (overlay.pageView?.pageCount ?? 1) - 1
                onClicked: overlay.pageView?.stepPage(1)
            }

            DankActionButton {
                visible: overlay.effectiveKind === "pdf" && (overlay.pageView?.pageCount ?? 0) > 1
                buttonSize: 30
                iconSize: 16
                iconName: "last_page"
                enabled: (overlay.pageView?.currentPage ?? 0) < (overlay.pageView?.pageCount ?? 1) - 1
                onClicked: overlay.pageView?.lastPage()
            }

            DankActionButton {
                buttonSize: 30
                iconSize: 16
                iconName: "zoom_out"
                enabled: overlay.zoom > 0.25
                onClicked: overlay.zoomBy(-1)
            }

            StyledText {
                Layout.preferredWidth: 48
                text: Math.round(overlay.zoom * 100) + "%"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                horizontalAlignment: Text.AlignHCenter
            }

            DankActionButton {
                buttonSize: 30
                iconSize: 16
                iconName: "zoom_in"
                enabled: overlay.zoom < 8
                onClicked: overlay.zoomBy(1)
            }

            DankActionButton {
                buttonSize: 30
                iconSize: 16
                iconName: "restart_alt"
                onClicked: overlay.reset()
            }

            DankActionButton {
                buttonSize: 30
                iconSize: 16
                iconName: "rotate_left"
                onClicked: overlay.rotateBy(-90)
            }

            DankActionButton {
                buttonSize: 30
                iconSize: 16
                iconName: "rotate_right"
                onClicked: overlay.rotateBy(90)
            }
        }

        Shortcut {
            sequence: "Escape"
            enabled: overlay.open
            onActivated: {
                if (overlay.findOpen)
                    overlay.closeFind();
                else
                    overlay.dismiss();
            }
        }
    }
}
