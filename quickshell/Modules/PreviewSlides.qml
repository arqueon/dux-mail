pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

Item {
    id: root

    property string path: ""
    property string mime: ""
    property int revision: 0
    property bool outlineOpen: false
    property bool notesOpen: true
    property var tooltipHost: null

    property bool loading: false
    property string errorText: ""
    property var slides: []
    property int currentSlide: 0
    property int requestId: 0
    property bool allSelected: false

    readonly property int slideCount: slides.length
    readonly property var activeSlide: (currentSlide >= 0 && currentSlide < slides.length) ? slides[currentSlide] : null
    readonly property bool hasNotes: (activeSlide?.notes ?? "") !== ""
    readonly property bool singleImageSlide: {
        const b = activeSlide?.blocks ?? [];
        return b.length === 1 && b[0].type === "image" && (b[0].src ?? "") !== "";
    }

    readonly property bool hasSelection: allSelected || blockArea.active

    signal copiedNotice(string message)

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    function load() {
        const req = ++requestId;
        allSelected = false;
        if (path === "") {
            slides = [];
            currentSlide = 0;
            return;
        }
        loading = true;
        errorText = "";
        DankMailService.previewAttachmentRich(path, {
            "mime": mime
        }, resp => {
            if (!root || req !== root.requestId)
                return;
            root.loading = false;
            if (!resp || resp.error || !resp.result || !resp.result.slides) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.slides = [];
                return;
            }
            root.slides = resp.result.slides.items ?? [];
            root.currentSlide = Math.max(0, Math.min(root.currentSlide, Math.max(0, root.slides.length - 1)));
        });
    }

    function goToSlide(idx) {
        if (slides.length === 0)
            return;
        allSelected = false;
        currentSlide = Math.max(0, Math.min(slides.length - 1, idx));
        slideScroll.contentY = 0;
    }

    function stepSlide(delta) {
        goToSlide(currentSlide + delta);
    }

    function scrollPage(direction) {
        stepSlide(direction);
    }

    function scrollStep(direction) {
        slideScroll.cancelFlick();
        slideScroll.isMomentumActive = false;
        slideScroll.momentumVelocity = 0;
        const maxY = Math.max(0, slideScroll.contentHeight - slideScroll.height);
        slideScroll.contentY = Math.max(0, Math.min(maxY, slideScroll.contentY + direction * Theme.fontSizeMedium * 4));
    }

    function selectAll() {
        if (!activeSlide)
            return;
        allSelected = true;
    }

    function copyCurrentSlide() {
        const txt = PreviewView.slideToPlainText(activeSlide);
        if (txt === "")
            return;
        DankMailService.copyText(txt);
        copiedNotice(I18n.tr("Copied slide text", "attachment preview"));
    }

    function copyAllSlides() {
        const txt = PreviewView.slidesToPlainText(slides, I18n.tr("Slide", "attachment preview"));
        if (txt === "")
            return;
        DankMailService.copyText(txt);
        copiedNotice(I18n.tr("Copied all slides", "attachment preview"));
    }

    function copyAllText() {
        copyCurrentSlide();
    }

    function copyImageAt(imgPath) {
        if (!imgPath || imgPath === "")
            return;
        DankMailService.copyImage(imgPath, resp => {
            if (resp && resp.error)
                root.copiedNotice(I18n.tr("Could not copy image: %1", "attachment preview").arg(String(resp.error)));
            else
                root.copiedNotice(I18n.tr("Image copied", "attachment preview"));
        });
    }

    function clearSelection() {
        allSelected = false;
        blockArea.clear();
    }

    // A focused block passes its own selection; the overlay and the toolbar
    // pass nothing and get whatever the focused block has selected.
    function copySelectionOrAll(selection) {
        if (!allSelected) {
            const focused = Window.window ? Window.window.activeFocusItem : null;
            const sel = PreviewView.cleanSelectedText(selection ?? (blockArea.selectedText() || focused?.selectedText) ?? "");
            if (sel !== "") {
                DankMailService.copyText(sel);
                copiedNotice(I18n.tr("Copied selection", "attachment preview"));
                return true;
            }
        }
        if (singleImageSlide && activeSlide?.blocks?.[0]?.src) {
            copyImageAt(activeSlide.blocks[0].src);
            return true;
        }
        copyCurrentSlide();
        return true;
    }

    // Menu of a text block. While everything is selected a block's selection
    // is its whole text, so "Copy" would copy that block alone: leave it out.
    function openMenu(source, mx, my, context) {
        openContextMenu(source, mx, my, context?.link ?? "", allSelected ? "" : (context?.selection ?? ""), "");
    }

    function openContextMenu(targetItem, mx, my, linkUrl, selectedText, tableTsv, imagePath) {
        const items = [];
        if (!allSelected && !selectedText)
            selectedText = blockArea.selectedText();
        if (imagePath && imagePath !== "") {
            items.push({
                "label": I18n.tr("Copy image", "context menu"),
                "icon": "image",
                "action": () => root.copyImageAt(imagePath)
            });
            items.push({ "separator": true });
        }
        if (linkUrl && linkUrl !== "") {
            items.push({
                "label": I18n.tr("Open link", "context menu"),
                "icon": "open_in_new",
                "action": () => DankMailService.openExternalUrl(linkUrl)
            });
            items.push({
                "label": I18n.tr("Copy link", "context menu"),
                "icon": "link",
                "sublabel": linkUrl,
                "action": () => {
                    DankMailService.copyText(linkUrl);
                    root.copiedNotice(I18n.tr("Link copied", "context menu"));
                }
            });
            items.push({ "separator": true });
        }
        if (selectedText && selectedText !== "") {
            items.push({
                "label": I18n.tr("Copy", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => {
                    DankMailService.copyText(selectedText);
                    root.copiedNotice(I18n.tr("Copied selection", "attachment preview"));
                }
            });
        }
        if (tableTsv && tableTsv !== "") {
            items.push({
                "label": I18n.tr("Copy table", "context menu"),
                "icon": "table_chart",
                "action": () => {
                    DankMailService.copyText(tableTsv);
                    root.copiedNotice(I18n.tr("Copied table (TSV)", "attachment preview"));
                }
            });
        }
        items.push({
            "label": I18n.tr("Select all", "context menu"),
            "icon": "select_all",
            "shortcut": "Ctrl+A",
            "action": () => root.selectAll()
        });
        items.push({
            "label": I18n.tr("Copy slide text", "context menu"),
            "icon": "content_copy",
            "action": () => root.copyCurrentSlide()
        });
        if (slideCount > 1) {
            items.push({
                "label": I18n.tr("Copy all slides", "context menu"),
                "icon": "library_books",
                "action": () => root.copyAllSlides()
            });
        }
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onActiveSlideChanged: clearSelection()
    onPathChanged: {
        currentSlide = 0;
        reloadTimer.restart();
    }
    onMimeChanged: reloadTimer.restart()
    onRevisionChanged: load()

    Timer {
        id: reloadTimer

        interval: 0
        onTriggered: root.load()
    }

    DankContextMenu {
        id: ctxMenu
    }

    PreviewOutline {
        id: slideOutline

        visible: root.outlineOpen && root.slideCount > 0
        anchors.top: parent.top
        anchors.bottom: navBar.top
        anchors.bottomMargin: Theme.spacingS
        anchors.left: parent.left
        minimumWidth: 130
        maximumWidth: 240
        items: root.slides.map((slide, i) => ({
            "title": slide.title ? `${i + 1}. ${slide.title}` : I18n.tr("Slide %1", "attachment preview").arg(i + 1)
        }))
        isCurrent: (item, index) => index === root.currentSlide
        onActivated: index => root.goToSlide(index)
    }

    Rectangle {
        id: slideCard

        anchors.top: parent.top
        anchors.left: slideOutline.visible ? slideOutline.right : parent.left
        anchors.leftMargin: slideOutline.visible ? Theme.spacingS : 0
        anchors.right: parent.right
        anchors.bottom: notesBox.visible ? notesBox.top : navBar.top
        anchors.bottomMargin: Theme.spacingS
        radius: Theme.cornerRadiusSmall
        color: Theme.surfaceContainer
        border.width: 1
        border.color: root.allSelected ? Theme.primary : Theme.outlineVariant
        visible: !root.loading && root.errorText === "" && root.activeSlide !== null

        Image {
            id: heroSlideImage

            visible: root.singleImageSlide
            anchors.fill: parent
            anchors.margins: Theme.spacingM
            source: visible ? Paths.toFileUrl(root.activeSlide.blocks[0].src) : ""
            sourceSize.width: PreviewView.decodeWidth(width, Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: mouse => {
                    root.openContextMenu(heroSlideImage, mouse.x, mouse.y, "", "", "", root.activeSlide?.blocks?.[0]?.src ?? "");
                    mouse.accepted = true;
                }
            }
        }

        DankFlickable {
            id: slideScroll

            visible: !root.singleImageSlide
            anchors.fill: parent
            anchors.margins: Theme.spacingM
            clip: true
            contentWidth: width
            contentHeight: slideContent.implicitHeight

            MouseArea {
                z: -1
                width: slideScroll.width
                height: Math.max(slideScroll.height, slideScroll.contentHeight)
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        root.openContextMenu(this, mouse.x, mouse.y, "", "", "");
                        mouse.accepted = true;
                    } else {
                        root.allSelected = false;
                        mouse.accepted = false;
                    }
                }
            }

            Column {
                id: slideContent

                width: Math.min(1120, slideScroll.width)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.spacingM

                Repeater {
                    model: root.activeSlide?.blocks ?? []

                    Item {
                        id: blk

                        required property var modelData

                        readonly property string bType: modelData.type ?? ""

                        width: slideContent.width
                        height: blkCol.implicitHeight

                        Column {
                            id: blkCol

                            width: parent.width
                            spacing: Theme.spacingXS

                            PreviewRichText {
                                visible: blk.bType === "heading" || blk.bType === "paragraph"
                                width: parent.width
                                runs: blk.modelData.runs
                                host: root
                                blockSelection: blockArea
                                font.pixelSize: blk.bType === "heading" ? Theme.fontSizeXLarge : Theme.fontSizeMedium
                                font.weight: blk.bType === "heading" ? Font.Bold : Theme.fontWeight
                            }

                            Image {
                                id: slideBlockImg

                                visible: blk.bType === "image" && (blk.modelData.src ?? "") !== ""
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width
                                height: status === Image.Ready && implicitWidth > 0
                                    ? Math.min(Math.max(380, slideScroll.height * 0.85), implicitHeight * (width / implicitWidth))
                                    : 0
                                source: visible ? Paths.toFileUrl(blk.modelData.src) : ""
                                sourceSize.width: PreviewView.decodeWidth(width, Screen.devicePixelRatio)
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.RightButton
                                    onPressed: mouse => {
                                        root.openContextMenu(slideBlockImg, mouse.x, mouse.y, "", "", "", blk.modelData.src ?? "");
                                        mouse.accepted = true;
                                    }
                                }
                            }

                            PreviewTableBlock {
                                visible: blk.bType === "table"
                                width: parent.width
                                maxWidth: parent.width
                                maxRows: 25
                                bordered: false
                                allSelected: root.allSelected
                                blockSelection: blockArea
                                blockData: blk.bType === "table" ? blk.modelData : ({})
                                onContextMenuRequested: (src, mx, my, tsv) => root.openContextMenu(src, mx, my, "", "", tsv)
                            }
                        }
                    }
                }
            }

            PreviewBlockSelection {
                id: blockArea

                width: slideScroll.width
                height: Math.max(slideScroll.height, slideScroll.contentHeight)
                host: root
                flickable: slideScroll
            }
        }
    }

    Rectangle {
        id: notesBox

        visible: root.notesOpen && root.hasNotes
        anchors.left: slideCard.left
        anchors.right: slideCard.right
        anchors.bottom: navBar.top
        anchors.bottomMargin: Theme.spacingS
        height: visible ? Math.min(120, notesEdit.implicitHeight + Theme.spacingM * 2 + 18) : 0
        radius: Theme.cornerRadiusSmall
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant

        Column {
            anchors.fill: parent
            anchors.margins: Theme.spacingS
            spacing: Theme.spacingXS

            StyledText {
                text: I18n.tr("Speaker notes", "attachment preview")
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
            }

            DankFlickable {
                width: parent.width
                height: Math.max(20, parent.height - 20)
                clip: true
                contentWidth: width
                contentHeight: notesEdit.implicitHeight

                PreviewSelectableText {
                    id: notesEdit

                    width: parent.width
                    host: root
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    text: root.activeSlide?.notes ?? ""
                    font.pixelSize: Theme.fontSizeSmall
                }
            }
        }
    }

    RowLayout {
        id: navBar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingXS

        DankActionButton {
            id: firstSlideBtn
            visible: root.width >= 320
            buttonSize: 28
            iconSize: 16
            iconName: "first_page"
            enabled: root.currentSlide > 0
            onClicked: root.goToSlide(0)
            onEntered: root.showTip(firstSlideBtn, I18n.tr("First slide", "attachment preview"))
            onExited: root.hideTip(firstSlideBtn)
        }

        DankActionButton {
            id: prevSlideBtn
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.currentSlide > 0
            onClicked: root.stepSlide(-1)
            onEntered: root.showTip(prevSlideBtn, I18n.tr("Previous slide", "attachment preview"))
            onExited: root.hideTip(prevSlideBtn)
        }

        StyledText {
            Layout.fillWidth: true
            text: root.slideCount > 0
                ? (root.width < 320
                    ? `${root.currentSlide + 1} / ${root.slideCount}`
                    : I18n.tr("Slide %1 of %2", "attachment preview").arg(root.currentSlide + 1).arg(root.slideCount))
                : ""
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        DankActionButton {
            id: notesBtn
            visible: root.hasNotes
            buttonSize: 28
            iconSize: 16
            iconName: "sticky_note_2"
            iconColor: root.notesOpen ? Theme.primary : Theme.surfaceText
            onClicked: root.notesOpen = !root.notesOpen
            onEntered: root.showTip(notesBtn, I18n.tr("Toggle speaker notes", "attachment preview"))
            onExited: root.hideTip(notesBtn)
        }

        DankActionButton {
            id: nextSlideBtn
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.currentSlide < root.slideCount - 1
            onClicked: root.stepSlide(1)
            onEntered: root.showTip(nextSlideBtn, I18n.tr("Next slide", "attachment preview"))
            onExited: root.hideTip(nextSlideBtn)
        }

        DankActionButton {
            id: lastSlideBtn
            visible: root.width >= 320
            buttonSize: 28
            iconSize: 16
            iconName: "last_page"
            enabled: root.currentSlide < root.slideCount - 1
            onClicked: root.goToSlide(root.slideCount - 1)
            onEntered: root.showTip(lastSlideBtn, I18n.tr("Last slide", "attachment preview"))
            onExited: root.hideTip(lastSlideBtn)
        }
    }

    StyledText {
        anchors.centerIn: parent
        visible: root.errorText !== ""
        text: root.errorText
        color: Theme.surfaceVariantText
        font.pixelSize: Theme.fontSizeMedium
    }
}
