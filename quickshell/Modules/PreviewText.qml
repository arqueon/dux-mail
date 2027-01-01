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
    property int revision: 0
    property string fileName: ""
    property string searchQuery: ""
    property var tooltipHost: null

    property string contentText: ""
    property bool binary: false
    property bool loading: false
    property string errorText: ""
    property int lineOffset: 0
    property int lineCount: 0
    property int totalLines: 0
    property bool hasMore: false
    property bool scanCapped: false
    property bool lineCut: false
    property int requestId: 0
    property string loadedPath: ""
    property int loadedOffset: -1
    property var matches: []
    property int currentMatch: -1

    readonly property int pageLines: 500
    readonly property int pageMaxBytes: 262144
    readonly property int copyAllMaxBytes: 2097152
    readonly property int matchCount: matches.length
    readonly property bool hasPrevPage: lineOffset > 0
    readonly property bool hasNextPage: hasMore

    signal copiedNotice(string message)

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    function clearFile() {
        loadedPath = "";
        loadedOffset = -1;
        contentText = "";
        binary = false;
        lineOffset = 0;
        lineCount = 0;
        totalLines = 0;
        hasMore = false;
        scanCapped = false;
        lineCut = false;
        matches = [];
        currentMatch = -1;
    }

    function loadPage(offset, keepScroll) {
        const req = ++requestId;
        const targetPath = path;
        const targetOffset = Math.max(0, offset);
        if (targetPath === "") {
            loading = false;
            errorText = "";
            clearFile();
            return;
        }
        loading = true;
        errorText = "";
        SyntaxService.ensureProbed();
        DankMailService.previewAttachmentText(targetPath, targetOffset, pageLines, pageMaxBytes, resp => {
            if (!root || req !== root.requestId)
                return;
            root.loading = false;
            if (!resp || resp.error || !resp.result) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.clearFile();
                return;
            }
            const data = resp.result;
            const sameView = keepScroll === true && root.loadedPath === targetPath && root.loadedOffset === targetOffset;
            const prevY = flick.contentY;
            const prevMatch = root.currentMatch;
            root.loadedPath = targetPath;
            root.loadedOffset = targetOffset;
            root.binary = data.binary === true;
            root.contentText = data.text ?? "";
            root.lineOffset = data.lineOffset ?? 0;
            root.lineCount = data.lines ?? 0;
            root.totalLines = data.totalLines ?? root.lineCount;
            root.hasMore = data.hasMore === true;
            root.scanCapped = data.scanCapped === true;
            root.lineCut = data.lineCut === true;
            if (sameView) {
                root.recomputeMatches(true, prevMatch);
                flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), prevY));
            } else {
                flick.contentY = 0;
                root.recomputeMatches(false, -1);
            }
        });
    }

    function prevPage() {
        if (hasPrevPage)
            loadPage(Math.max(0, lineOffset - pageLines), false);
    }

    function nextPage() {
        if (hasNextPage)
            loadPage(lineOffset + Math.max(1, lineCount), false);
    }

    function recomputeMatches(keepPosition, previousMatch) {
        const q = searchQuery.trim().toLowerCase();
        if (q === "" || contentText === "") {
            matches = [];
            currentMatch = -1;
            return;
        }
        const hay = contentText.toLowerCase();
        const found = [];
        let pos = 0;
        while (found.length < 500) {
            const idx = hay.indexOf(q, pos);
            if (idx < 0)
                break;
            found.push({
                "start": idx,
                "end": idx + q.length
            });
            pos = idx + q.length;
        }
        matches = found;
        if (keepPosition === true) {
            currentMatch = found.length > 0 ? Math.min(Math.max(0, previousMatch), found.length - 1) : -1;
            return;
        }
        currentMatch = found.length > 0 ? 0 : -1;
        revealMatch();
    }

    function stepMatch(delta) {
        if (matches.length === 0)
            return;
        currentMatch = (currentMatch + delta + matches.length) % matches.length;
        revealMatch();
    }

    function revealMatch() {
        if (currentMatch < 0 || currentMatch >= matches.length)
            return;
        const m = matches[currentMatch];
        editor.select(m.start, m.end);
        const rect = editor.positionToRectangle(m.start);
        const targetY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), rect.y - flick.height / 3));
        flick.contentY = targetY;
    }

    function scrollPage(direction) {
        flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + direction * flick.height * 0.85));
    }

    function scrollStep(direction) {
        flick.cancelFlick();
        flick.isMomentumActive = false;
        flick.momentumVelocity = 0;
        const maxY = Math.max(0, flick.contentHeight - flick.height);
        flick.contentY = Math.max(0, Math.min(maxY, flick.contentY + direction * Theme.fontSizeMedium * 4));
    }

    function selectAll() {
        if (binary || contentText === "")
            return;
        editor.forceActiveFocus();
        editor.selectAll();
    }

    function copySelectionOrAll() {
        const sel = PreviewView.cleanSelectedText(editor.selectedText);
        if (sel !== "") {
            DankMailService.copyText(sel);
            copiedNotice(I18n.tr("Copied selection", "attachment preview"));
            return true;
        }
        copyAllText();
        return true;
    }

    function copyAllText() {
        if (binary || path === "")
            return;
        if (!hasMore && lineOffset === 0) {
            if (contentText !== "") {
                DankMailService.copyText(contentText);
                copiedNotice(I18n.tr("Copied all text", "attachment preview"));
            }
            return;
        }
        DankMailService.previewAttachmentTextAll(path, copyAllMaxBytes, resp => {
            if (!resp || resp.error || !resp.result) {
                if (contentText !== "") {
                    DankMailService.copyText(contentText);
                    copiedNotice(I18n.tr("Copied visible text", "attachment preview"));
                }
                return;
            }
            const data = resp.result;
            if (data.binary || !data.text)
                return;
            DankMailService.copyText(data.text);
            if (data.truncated === true)
                copiedNotice(I18n.tr("Copied text (first 2 MB)", "attachment preview"));
            else
                copiedNotice(I18n.tr("Copied all text", "attachment preview"));
        });
    }

    function openContextMenu(targetItem, mx, my) {
        const sel = PreviewView.cleanSelectedText(editor.selectedText);
        const items = [];
        if (sel !== "") {
            items.push({
                "label": I18n.tr("Copy", "context menu"),
                "icon": "content_copy",
                "shortcut": "Ctrl+C",
                "action": () => {
                    DankMailService.copyText(sel);
                    root.copiedNotice(I18n.tr("Copied selection", "attachment preview"));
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

    onPathChanged: loadPage(0, false)
    onRevisionChanged: loadPage(loadedPath === path ? lineOffset : 0, true)
    onSearchQueryChanged: recomputeMatches(false, -1)

    DankContextMenu {
        id: ctxMenu
    }

    Loader {
        id: highlighterLoader

        active: SyntaxService.available && !root.binary && root.contentText !== ""
        source: active ? "PreviewHighlighter.qml" : ""
        onLoaded: {
            item.textDocument = Qt.binding(() => editor);
            item.fileName = Qt.binding(() => root.fileName);
            item.lightMode = Qt.binding(() => Theme.isLightMode);
        }
    }

    DankFlickable {
        id: flick

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: pageBar.visible ? pageBar.top : parent.bottom
        anchors.bottomMargin: pageBar.visible ? Theme.spacingS : 0
        clip: true
        contentWidth: width
        contentHeight: editor.contentHeight
        visible: !root.binary && root.errorText === ""

        TextEdit {
            id: editor

            width: flick.width
            height: Math.max(flick.height, contentHeight)
            text: root.contentText
            readOnly: true
            selectByMouse: true
            persistentSelection: true
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
            font.family: Theme.monoFontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceText
            selectionColor: Theme.primarySelected
            selectedTextColor: Theme.surfaceText
            renderType: Text.NativeRendering
            leftPadding: Theme.spacingS
            rightPadding: Theme.spacingS
            topPadding: Theme.spacingXS
            bottomPadding: Theme.spacingXS

            Keys.onPressed: event => {
                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
                    root.selectAll();
                    event.accepted = true;
                } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                    root.copySelectionOrAll();
                    event.accepted = true;
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: mouse => {
                    root.openContextMenu(editor, mouse.x, mouse.y);
                    mouse.accepted = true;
                }
            }
        }
    }

    StyledText {
        anchors.centerIn: parent
        visible: root.binary || root.errorText !== ""
        text: root.errorText !== "" ? root.errorText : I18n.tr("Binary file", "attachment preview")
        color: Theme.surfaceVariantText
        font.pixelSize: Theme.fontSizeMedium
    }

    RowLayout {
        id: pageBar

        visible: root.hasPrevPage || root.hasNextPage || root.scanCapped || root.lineCut
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingS

        DankActionButton {
            id: prevLinesBtn
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.hasPrevPage
            onClicked: root.prevPage()
            onEntered: root.showTip(prevLinesBtn, I18n.tr("Previous lines", "attachment preview"))
            onExited: root.hideTip(prevLinesBtn)
        }

        StyledText {
            Layout.fillWidth: true
            text: root.lineCut
                ? I18n.tr("Line %1 is too long to show whole", "attachment preview").arg(root.lineOffset + root.lineCount)
                : root.scanCapped
                ? I18n.tr("Lines %1–%2 of %3+", "attachment preview").arg(root.lineOffset + 1).arg(root.lineOffset + root.lineCount).arg(root.totalLines)
                : I18n.tr("Lines %1–%2 of %3", "attachment preview").arg(root.lineOffset + 1).arg(root.lineOffset + root.lineCount).arg(root.totalLines)
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        DankActionButton {
            id: nextLinesBtn
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.hasNextPage
            onClicked: root.nextPage()
            onEntered: root.showTip(nextLinesBtn, I18n.tr("Next lines", "attachment preview"))
            onExited: root.hideTip(nextLinesBtn)
        }
    }
}
