pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import "../Common/BodyFormatter.js" as BodyFormatter

// Renders Markdown, HTML, or plain-text bodies as chunked RichText delegates
// inside a DankFlickable. Keeping every TextEdit chunk well below Qt Quick's
// QQuickTextEdit largeTextSizeThreshold (10,000 chars) and isolating tables and
// code blocks prevents Qt 6 viewport-culling from skipping sections on large
// drafts or long emails, and keeps live split-preview edits snappy via
// incremental ListModel diffing.
Item {
    id: root

    property string rawText: ""
    property string formatMode: "markdown" // "markdown" | "html" | "plain"
    property bool markdownItalics: true
    property string documentKey: ""
    property real contentPadding: 0
    property real maxContentWidth: 0
    property bool allSelected: false
    property string hoveredLink: ""

    readonly property int chunkCount: chunkModel.count

    property bool _dirtyWhileHidden: false

    signal linkActivated(string url)
    signal copiedNotice(string message)

    function resetScroll() {
        flick.cancelFlick();
        flick.isMomentumActive = false;
        flick.momentumVelocity = 0;
        flick.contentY = 0;
    }

    function activateLink(rawUrl) {
        const clean = BodyFormatter.unwrapUrl ? BodyFormatter.unwrapUrl(rawUrl) : String(rawUrl || "");
        if (BodyFormatter.safeUrl(clean))
            linkActivated(clean);
    }

    function selectAll() {
        if (chunkModel.count === 0)
            return;
        allSelected = true;
        flick.forceActiveFocus();
    }

    function copyAllText() {
        if (rawText === "")
            return;
        DankMailService.copyText(rawText);
        copiedNotice(I18n.tr("Copied all text", "attachment preview"));
    }

    function computeChunks() {
        if (rawText === "")
            return [];
        if (formatMode === "html")
            return BodyFormatter.splitHtmlBlocks(rawText);
        if (formatMode === "plain")
            return BodyFormatter.formatPlainBlocks(rawText);
        return BodyFormatter.formatBlocks(rawText, {
            "linkColor": String(Theme.primary),
            "quoteColor": String(Theme.surfaceTextMedium),
            "linkLabel": I18n.tr("Link", "message body"),
            "markdownItalics": markdownItalics,
            "headingColor": String(Theme.primary),
            "codeBg": String(Theme.surfaceContainer),
            "tableHeaderColor": String(Theme.surfaceContainerHigh),
            "monoFont": String(Theme.monoFontFamily),
            "monoSize": Theme.fontSizeSmall
        });
    }

    function rebuildChunks() {
        rebuildTimer.stop();
        _dirtyWhileHidden = false;
        const chunks = computeChunks();
        const common = Math.min(chunks.length, chunkModel.count);
        for (let i = 0; i < common; i++) {
            if (chunkModel.get(i).html !== chunks[i])
                chunkModel.setProperty(i, "html", chunks[i]);
        }
        for (let i = common; i < chunks.length; i++) {
            chunkModel.append({
                "html": chunks[i]
            });
        }
        if (chunkModel.count > chunks.length)
            chunkModel.remove(chunks.length, chunkModel.count - chunks.length);
        if (chunks.length === 0) {
            allSelected = false;
            hoveredLink = "";
        }
    }

    function scheduleRebuild(immediate) {
        if (!visible) {
            _dirtyWhileHidden = true;
            return;
        }
        if (immediate || rawText.length < 3000) {
            rebuildChunks();
        } else {
            rebuildTimer.restart();
        }
    }

    function openContextMenu(targetItem, mx, my, rawLink, selectedPlain) {
        const link = rawLink && rawLink !== "" ? (BodyFormatter.unwrapUrl ? BodyFormatter.unwrapUrl(rawLink) : rawLink) : "";
        const sel = BodyFormatter.stripSoftBreaks(selectedPlain || "");
        const items = [];
        if (link !== "" && BodyFormatter.safeUrl(link)) {
            items.push({
                "label": I18n.tr("Open link", "context menu"),
                "icon": "open_in_new",
                "action": () => root.linkActivated(link)
            });
            items.push({
                "label": I18n.tr("Copy link", "context menu"),
                "icon": "link",
                "sublabel": link,
                "action": () => {
                    DankMailService.copyText(link);
                    root.copiedNotice(I18n.tr("Link copied", "context menu"));
                }
            });
            items.push({ "separator": true });
        }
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
        if (root.rawText !== "") {
            items.push({
                "label": I18n.tr("Copy all text", "context menu"),
                "icon": "content_copy",
                "action": () => root.copyAllText()
            });
        }
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onRawTextChanged: {
        allSelected = false;
        scheduleRebuild(false);
    }
    onFormatModeChanged: {
        allSelected = false;
        scheduleRebuild(true);
    }
    onMarkdownItalicsChanged: scheduleRebuild(true)
    onDocumentKeyChanged: resetScroll()
    onVisibleChanged: {
        if (visible && (_dirtyWhileHidden || (chunkModel.count === 0 && rawText !== "")))
            rebuildChunks();
    }

    Component.onCompleted: {
        if (visible)
            rebuildChunks();
        else if (rawText !== "")
            _dirtyWhileHidden = true;
    }

    Connections {
        target: Theme
        function onPrimaryChanged() { root.scheduleRebuild(false); }
        function onSurfaceTextMediumChanged() { root.scheduleRebuild(false); }
        function onSurfaceContainerChanged() { root.scheduleRebuild(false); }
        function onSurfaceContainerHighChanged() { root.scheduleRebuild(false); }
        function onMonoFontFamilyChanged() { root.scheduleRebuild(false); }
        function onFontSizeSmallChanged() { root.scheduleRebuild(false); }
    }

    Timer {
        id: rebuildTimer
        interval: 110
        repeat: false
        onTriggered: root.rebuildChunks()
    }

    ListModel {
        id: chunkModel
    }

    DankContextMenu {
        id: ctxMenu
    }

    DankFlickable {
        id: flick

        anchors.fill: parent
        contentWidth: width
        contentHeight: Math.max(contentCol.implicitHeight + root.contentPadding * 2, height)
        clip: true

        Keys.onPressed: event => {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
                root.selectAll();
                event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C && root.allSelected) {
                root.copyAllText();
                event.accepted = true;
            }
        }

        MouseArea {
            z: -1
            width: flick.width
            height: Math.max(flick.height, flick.contentHeight)
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    root.openContextMenu(this, mouse.x, mouse.y, "", "");
                    mouse.accepted = true;
                } else {
                    root.allSelected = false;
                    mouse.accepted = false;
                }
            }
        }

        Column {
            id: contentCol

            x: root.contentPadding
            y: root.contentPadding
            width: {
                const avail = Math.max(0, flick.width - root.contentPadding * 2);
                return root.maxContentWidth > 0 ? Math.min(avail, root.maxContentWidth) : avail;
            }
            spacing: 0

            Repeater {
                id: chunkRepeater
                model: chunkModel

                delegate: Item {
                    id: chunkDelegate

                    required property int index
                    required property string html

                    width: contentCol.width
                    height: chunkEdit.implicitHeight

                    Rectangle {
                        z: -1
                        anchors.fill: parent
                        anchors.margins: -2
                        radius: Theme.cornerRadiusSmall
                        color: Theme.primarySelected
                        opacity: root.allSelected ? 0.32 : 0
                        visible: root.allSelected
                    }

                    TextEdit {
                        id: chunkEdit

                        width: parent.width
                        readOnly: true
                        selectByMouse: true
                        persistentSelection: true
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.RichText
                        color: Theme.surfaceText
                        selectionColor: Theme.primarySelected
                        selectedTextColor: Theme.surfaceText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        text: chunkDelegate.html

                        onActiveFocusChanged: {
                            if (activeFocus)
                                root.allSelected = false;
                        }
                        onHoveredLinkChanged: root.hoveredLink = hoveredLink
                        onLinkActivated: link => root.activateLink(link)

                        Keys.onPressed: event => {
                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
                                root.selectAll();
                                event.accepted = true;
                            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                                if (root.allSelected) {
                                    root.copyAllText();
                                    event.accepted = true;
                                } else {
                                    const sel = BodyFormatter.stripSoftBreaks(chunkEdit.selectedText);
                                    if (sel !== "") {
                                        DankMailService.copyText(sel);
                                        root.copiedNotice(I18n.tr("Copied selection", "attachment preview"));
                                        event.accepted = true;
                                    }
                                }
                            }
                        }

                        HoverHandler {
                            cursorShape: chunkEdit.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                        }

                        TapHandler {
                            onTapped: eventPoint => {
                                root.allSelected = false;
                                if (chunkEdit.selectedText !== "")
                                    return;
                                const target = chunkEdit.linkAt(eventPoint.position.x, eventPoint.position.y) || chunkEdit.hoveredLink;
                                if (target && target !== "")
                                    root.activateLink(target);
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onPressed: mouse => {
                                const link = chunkEdit.linkAt(mouse.x, mouse.y) || "";
                                root.openContextMenu(chunkEdit, mouse.x, mouse.y, link, chunkEdit.selectedText);
                                mouse.accepted = true;
                            }
                        }
                    }
                }
            }
        }
    }
}
