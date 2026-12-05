pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets

Item {
    id: root

    property string path: ""
    property string fileName: ""
    property string searchQuery: ""

    property string contentText: ""
    property bool binary: false
    property bool loading: false
    property string errorText: ""
    property int lineOffset: 0
    property int lineCount: 0
    property int totalLines: 0
    property bool hasMore: false
    property int requestId: 0
    property var matches: []
    property int currentMatch: -1

    readonly property int pageLines: 500
    readonly property int pageMaxBytes: 262144
    readonly property int matchCount: matches.length
    readonly property bool hasPrevPage: lineOffset > 0
    readonly property bool hasNextPage: hasMore

    function loadPage(offset) {
        const req = ++requestId;
        if (path === "") {
            contentText = "";
            return;
        }
        loading = true;
        errorText = "";
        SyntaxService.ensureProbed();
        DankMailService.previewAttachmentText(path, Math.max(0, offset), pageLines, pageMaxBytes, resp => {
            if (!root || req !== root.requestId)
                return;
            root.loading = false;
            if (!resp || resp.error || !resp.result) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.contentText = "";
                return;
            }
            const data = resp.result;
            root.binary = data.binary === true;
            root.contentText = data.text ?? "";
            root.lineOffset = data.lineOffset ?? 0;
            root.lineCount = data.lines ?? 0;
            root.totalLines = data.totalLines ?? root.lineCount;
            root.hasMore = data.hasMore === true;
            flick.contentY = 0;
            root.recomputeMatches();
        });
    }

    function prevPage() {
        if (hasPrevPage)
            loadPage(Math.max(0, lineOffset - pageLines));
    }

    function nextPage() {
        if (hasNextPage)
            loadPage(lineOffset + Math.max(1, lineCount));
    }

    function recomputeMatches() {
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

    onPathChanged: loadPage(0)
    onSearchQueryChanged: recomputeMatches()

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

        visible: root.hasPrevPage || root.hasNextPage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingS

        DankActionButton {
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.hasPrevPage
            onClicked: root.prevPage()
        }

        StyledText {
            Layout.fillWidth: true
            text: I18n.tr("Lines %1–%2 of %3", "attachment preview").arg(root.lineOffset + 1).arg(root.lineOffset + root.lineCount).arg(root.totalLines)
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        DankActionButton {
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.hasNextPage
            onClicked: root.nextPage()
        }
    }
}
