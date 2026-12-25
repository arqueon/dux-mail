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
    property var tooltipHost: null

    property bool loading: false
    property string errorText: ""
    property var blocks: []
    property var outline: []
    property var warnings: []
    property bool sourceToggle: false
    property int requestId: 0
    property int blockPage: 0
    property int pendingLocalJump: -1
    property bool allSelected: false

    readonly property int blockPageSize: 300
    readonly property int pageCount: Math.max(1, Math.ceil(blocks.length / blockPageSize))
    readonly property var visibleBlocks: blocks.slice(blockPage * blockPageSize, (blockPage + 1) * blockPageSize)
    readonly property bool hasOutline: outline.length > 0
    readonly property int sectionCount: outline.length

    signal copiedNotice(string message)

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    function componentFor(bType) {
        switch (bType) {
        case "heading":
        case "paragraph":
            return textBlockComp;
        case "blockquote":
            return quoteBlockComp;
        case "code":
            return codeBlockComp;
        case "list":
            return listBlockComp;
        case "table":
            return tableBlockComp;
        case "image":
            return imageBlockComp;
        case "page_break":
            return pageBreakComp;
        case "thematic_break":
            return thematicBreakComp;
        default:
            return null;
        }
    }

    function warningText(w) {
        const count = w?.count ?? 0;
        switch (w?.code) {
        case "input_truncated":
            return I18n.tr("Only the beginning of this document is shown", "attachment preview");
        case "blocks_capped":
            return I18n.tr("Preview stops at the block limit", "attachment preview");
        case "remote_image_blocked":
            return I18n.tr("Remote images blocked: %1", "attachment preview").arg(count);
        case "asset_escape_blocked":
            return I18n.tr("Images outside the document folder skipped: %1", "attachment preview").arg(count);
        case "unsafe_content_omitted":
            return I18n.tr("Scripts and embedded content omitted: %1", "attachment preview").arg(count);
        default:
            return w?.message ?? "";
        }
    }

    function resetScroll() {
        docFlick.cancelFlick();
        docFlick.isMomentumActive = false;
        docFlick.momentumVelocity = 0;
        docFlick.contentY = 0;
    }

    function load() {
        const req = ++requestId;
        allSelected = false;
        if (path === "") {
            blocks = [];
            outline = [];
            warnings = [];
            sourceToggle = false;
            blockPage = 0;
            pendingLocalJump = -1;
            resetScroll();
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
            if (!resp || resp.error || !resp.result) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.blocks = [];
                root.outline = [];
                root.warnings = [];
                root.sourceToggle = false;
                root.blockPage = 0;
                root.pendingLocalJump = -1;
                return;
            }
            const data = resp.result;
            root.blockPage = 0;
            root.pendingLocalJump = -1;
            root.blocks = data.blocks ?? [];
            root.outline = data.outline ?? [];
            root.warnings = data.warnings ?? [];
            root.sourceToggle = data.sourceToggle === true;
            root.resetScroll();
        });
    }

    function scrollToLocalIndex(localIdx) {
        if (localIdx < 0 || localIdx >= blockRepeater.count)
            return;
        const item = blockRepeater.itemAt(localIdx);
        if (!item)
            return;
        docFlick.cancelFlick();
        docFlick.isMomentumActive = false;
        docFlick.momentumVelocity = 0;
        const maxY = Math.max(0, docFlick.contentHeight - docFlick.height);
        docFlick.contentY = Math.max(0, Math.min(maxY, item.y));
    }

    function jumpToBlock(index) {
        if (index < 0 || index >= blocks.length)
            return;
        const targetPage = Math.floor(index / blockPageSize);
        const localIdx = index % blockPageSize;
        if (targetPage !== blockPage) {
            pendingLocalJump = localIdx;
            blockPage = targetPage;
            Qt.callLater(() => {
                if (pendingLocalJump >= 0) {
                    const idx = pendingLocalJump;
                    pendingLocalJump = -1;
                    scrollToLocalIndex(idx);
                }
            });
            return;
        }
        scrollToLocalIndex(localIdx);
    }

    function goToPage(nextPage) {
        const clamped = Math.max(0, Math.min(pageCount - 1, nextPage));
        if (clamped === blockPage)
            return;
        pendingLocalJump = -1;
        blockPage = clamped;
        resetScroll();
    }

    function currentTopBlockIndex() {
        const base = blockPage * blockPageSize;
        const threshold = docFlick.contentY + 8;
        let top = base;
        for (let i = 0; i < blockRepeater.count; i++) {
            const item = blockRepeater.itemAt(i);
            if (!item)
                continue;
            if (item.y <= threshold)
                top = base + i;
            else
                break;
        }
        return top;
    }

    function stepSection(delta) {
        if (outline.length === 0)
            return;
        const topIdx = currentTopBlockIndex();
        let cur = 0;
        for (let i = 0; i < outline.length; i++) {
            if (outline[i].target <= topIdx)
                cur = i;
        }
        const next = Math.max(0, Math.min(outline.length - 1, cur + delta));
        jumpToBlock(outline[next].target);
    }

    function scrollPage(direction) {
        docFlick.cancelFlick();
        docFlick.isMomentumActive = false;
        docFlick.momentumVelocity = 0;
        const maxY = Math.max(0, docFlick.contentHeight - docFlick.height);
        docFlick.contentY = Math.max(0, Math.min(maxY, docFlick.contentY + direction * docFlick.height * 0.85));
    }

    function selectAll() {
        if (blocks.length === 0)
            return;
        allSelected = true;
    }

    function copyAllText() {
        const txt = PreviewView.blocksToPlainText(blocks);
        if (txt === "")
            return;
        DankMailService.copyText(txt);
        copiedNotice(I18n.tr("Copied all text", "attachment preview"));
    }

    function copySelectionOrAll() {
        const focused = Window.window ? Window.window.activeFocusItem : null;
        if (!allSelected && focused && focused.selectedText !== undefined) {
            const sel = PreviewView.cleanSelectedText(focused.selectedText);
            if (sel !== "") {
                DankMailService.copyText(sel);
                copiedNotice(I18n.tr("Copied selection", "attachment preview"));
                return true;
            }
        }
        copyAllText();
        return true;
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

    function openContextMenu(targetItem, mx, my, linkUrl, selectedText, tableTsv, imagePath) {
        const items = [];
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
            "label": I18n.tr("Copy all text", "context menu"),
            "icon": "content_copy",
            "action": () => root.copyAllText()
        });
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onPathChanged: reloadTimer.restart()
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

    Component {
        id: textBlockComp

        PreviewRichText {
            property var blockData: ({})
            property real maxWidth: 600

            readonly property string bType: blockData?.type ?? ""

            width: maxWidth
            runs: blockData?.runs
            allSelected: root.allSelected
            font.pixelSize: {
                if (bType !== "heading")
                    return Theme.fontSizeMedium;
                switch (blockData?.level ?? 1) {
                case 1:
                    return Theme.fontSizeXLarge + 4;
                case 2:
                    return Theme.fontSizeXLarge;
                case 3:
                    return Theme.fontSizeLarge;
                default:
                    return Theme.fontSizeMedium;
                }
            }
            font.weight: bType === "heading" ? Font.Bold : Theme.fontWeight
            onActiveFocusChanged: {
                if (activeFocus)
                    root.allSelected = false;
            }
            onContextMenuRequested: (src, mx, my, link, sel) => root.openContextMenu(src, mx, my, link, sel, "")
        }
    }

    Component {
        id: quoteBlockComp

        Rectangle {
            id: quoteBox

            property var blockData: ({})
            property real maxWidth: 600

            width: maxWidth
            implicitHeight: quoteEdit.contentHeight + Theme.spacingS * 2
            height: implicitHeight
            radius: Theme.cornerRadiusSmall
            color: Theme.surfaceContainer

            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                width: 3
                radius: 2
                color: Theme.primary
            }

            PreviewRichText {
                id: quoteEdit

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Theme.spacingM
                anchors.rightMargin: Theme.spacingS
                anchors.topMargin: Theme.spacingS
                runs: quoteBox.blockData?.runs
                allSelected: root.allSelected
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeMedium
                font.italic: true
                onActiveFocusChanged: {
                    if (activeFocus)
                        root.allSelected = false;
                }
                onContextMenuRequested: (src, mx, my, link, sel) => root.openContextMenu(src, mx, my, link, sel, "")
            }
        }
    }

    Component {
        id: codeBlockComp

        Rectangle {
            id: codeBox

            property var blockData: ({})
            property real maxWidth: 600

            width: maxWidth
            implicitHeight: codeEdit.contentHeight + Theme.spacingM * 2
            height: implicitHeight
            radius: Theme.cornerRadiusSmall
            color: root.allSelected
                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.12)
                : Theme.surfaceContainer
            border.width: 1
            border.color: root.allSelected ? Theme.primary : Theme.outlineVariant

            TextEdit {
                id: codeEdit

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Theme.spacingM
                anchors.rightMargin: Theme.spacingM
                anchors.topMargin: Theme.spacingM
                readOnly: true
                selectByMouse: true
                persistentSelection: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                text: codeBox.blockData?.text ?? ""
                color: Theme.surfaceText
                selectionColor: Theme.primarySelected
                selectedTextColor: Theme.surfaceText
                font.family: Theme.monoFontFamily
                font.pixelSize: Theme.fontSizeSmall
                onActiveFocusChanged: {
                    if (activeFocus)
                        root.allSelected = false;
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onPressed: mouse => {
                        root.openContextMenu(codeEdit, mouse.x, mouse.y, "", PreviewView.cleanSelectedText(codeEdit.selectedText), "");
                        mouse.accepted = true;
                    }
                }
            }
        }
    }

    Component {
        id: listBlockComp

        Column {
            id: listCol

            property var blockData: ({})
            property real maxWidth: 600

            width: maxWidth
            spacing: Theme.spacingXS

            Repeater {
                model: listCol.blockData?.items ?? []

                Row {
                    id: listRow

                    required property var modelData
                    required property int index

                    width: listCol.width
                    leftPadding: Math.min(modelData.depth ?? 0, 6) * Theme.spacingM
                    spacing: Theme.spacingS

                    StyledText {
                        text: {
                            if (listRow.modelData.checked === true)
                                return "☑";
                            if (listRow.modelData.checked === false)
                                return "☐";
                            if (listRow.modelData.ordered === true)
                                return `${listRow.modelData.number ?? (listRow.index + 1)}.`;
                            return listCol.blockData?.ordered ? `${listRow.index + 1}.` : "•";
                        }
                        color: listRow.modelData.checked === true ? Theme.primary : Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeMedium
                    }

                    PreviewRichText {
                        width: Math.max(1, listRow.width - listRow.leftPadding - 28)
                        runs: listRow.modelData.runs
                        allSelected: root.allSelected
                        font.pixelSize: Theme.fontSizeMedium
                        onActiveFocusChanged: {
                            if (activeFocus)
                                root.allSelected = false;
                        }
                        onContextMenuRequested: (src, mx, my, link, sel) => root.openContextMenu(src, mx, my, link, sel, "")
                    }
                }
            }
        }
    }

    Component {
        id: tableBlockComp

        PreviewTableBlock {
            allSelected: root.allSelected
            onContextMenuRequested: (src, mx, my, tsv) => root.openContextMenu(src, mx, my, "", "", tsv)
        }
    }

    Component {
        id: imageBlockComp

        Image {
            id: docImg

            property var blockData: ({})
            property real maxWidth: 600

            readonly property string imgSrc: blockData?.src ?? ""

            width: Math.min(maxWidth, 640)
            height: status === Image.Ready ? Math.min(420, sourceSize.height * (width / Math.max(1, sourceSize.width))) : 0
            source: imgSrc !== "" ? Paths.toFileUrl(imgSrc) : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: mouse => {
                    root.openContextMenu(docImg, mouse.x, mouse.y, "", "", "", docImg.imgSrc);
                    mouse.accepted = true;
                }
            }
        }
    }

    Component {
        id: pageBreakComp

        RowLayout {
            property var blockData: ({})
            property real maxWidth: 600

            width: maxWidth
            spacing: Theme.spacingS

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.outlineVariant
            }

            StyledText {
                text: I18n.tr("Page %1", "attachment preview").arg(blockData?.page ?? 2)
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.outlineVariant
            }
        }
    }

    Component {
        id: thematicBreakComp

        Rectangle {
            property var blockData: ({})
            property real maxWidth: 600

            width: maxWidth
            height: 1
            color: Theme.outlineVariant
        }
    }

    PreviewOutline {
        id: outlinePanel

        visible: root.outlineOpen && root.hasOutline
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        items: root.outline
        baseLevel: 1
        onActivated: (index, item) => root.jumpToBlock(item.target ?? 0)
    }

    Item {
        id: docHost

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: outlinePanel.visible ? outlinePanel.right : parent.left
        anchors.leftMargin: outlinePanel.visible ? Theme.spacingS : 0
        anchors.right: parent.right

        Rectangle {
            id: warningBanner

            visible: root.warnings.length > 0
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? warnText.implicitHeight + Theme.spacingS * 2 : 0
            radius: Theme.cornerRadiusSmall
            color: Theme.surfaceContainerHigh

            StyledText {
                id: warnText

                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: Theme.spacingS
                text: root.warnings.map(w => root.warningText(w)).filter(t => t !== "").join(" · ")
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.Wrap
            }
        }

        DankFlickable {
            id: docFlick

            anchors.top: warningBanner.visible ? warningBanner.bottom : parent.top
            anchors.topMargin: warningBanner.visible ? Theme.spacingS : 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: pageBar.visible ? pageBar.top : parent.bottom
            anchors.bottomMargin: pageBar.visible ? Theme.spacingXS : 0
            clip: true
            contentWidth: width
            contentHeight: docColumn.implicitHeight + Theme.spacingL
            visible: !root.loading && root.errorText === ""

            MouseArea {
                z: -1
                width: docFlick.width
                height: Math.max(docFlick.height, docFlick.contentHeight)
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
                id: docColumn

                readonly property real maxWidth: Math.max(1, Math.min(880, docFlick.width - Theme.spacingL))

                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.spacingXS
                width: maxWidth
                spacing: Theme.spacingM

                Repeater {
                    id: blockRepeater

                    model: root.visibleBlocks

                    Loader {
                        id: blockLoader

                        required property var modelData
                        required property int index

                        width: docColumn.width
                        sourceComponent: root.componentFor(modelData?.type ?? "")
                        onLoaded: {
                            if (!item)
                                return;
                            item.blockData = Qt.binding(() => blockLoader.modelData);
                            item.maxWidth = Qt.binding(() => docColumn.width);
                        }
                    }
                }
            }
        }

        RowLayout {
            id: pageBar

            visible: root.pageCount > 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Theme.spacingS

            DankActionButton {
                id: prevSecBtn
                buttonSize: 28
                iconSize: 16
                iconName: "chevron_left"
                enabled: root.blockPage > 0
                onClicked: root.goToPage(root.blockPage - 1)
                onEntered: root.showTip(prevSecBtn, I18n.tr("Previous section", "attachment preview"))
                onExited: root.hideTip(prevSecBtn)
            }

            StyledText {
                Layout.fillWidth: true
                text: I18n.tr("Part %1 of %2", "attachment preview").arg(root.blockPage + 1).arg(root.pageCount)
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            DankActionButton {
                id: nextSecBtn
                buttonSize: 28
                iconSize: 16
                iconName: "chevron_right"
                enabled: root.blockPage < root.pageCount - 1
                onClicked: root.goToPage(root.blockPage + 1)
                onEntered: root.showTip(nextSecBtn, I18n.tr("Next section", "attachment preview"))
                onExited: root.hideTip(nextSecBtn)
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
}
