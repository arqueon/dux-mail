import QtQuick
import qs.Common
import "../Common/PreviewView.js" as PreviewView

// Read-only text of a document or slide viewer. host is that viewer:
// allSelected, selectAll(), copySelectionOrAll(selection), openMenu(source, x, y, context).
TextEdit {
    id: edit

    property var host: null
    // With blockSelection the text is one unit of a PreviewBlockSelection, which then does the selecting.
    property var blockSelection: null
    // Units with the same group copy as lines of one block.
    property var copyGroup: edit
    // Goes before the text when it is copied from its start.
    property string copyPrefix: ""
    property string linePrefix: ""

    readonly property bool allSelected: host?.allSelected === true
    readonly property int unitLength: length
    property bool syncing: false

    function positionNear(x, y) {
        return positionAt(x, y);
    }

    function selectBetween(start, end) {
        if (start >= end) {
            if (selectionStart !== selectionEnd)
                deselect();
            return;
        }
        if (selectionStart !== start || selectionEnd !== end)
            select(start, end);
    }

    function wordAt(position) {
        cursorPosition = position;
        selectWord();
        return [selectionStart, selectionEnd];
    }

    function linkNear(x, y) {
        return linkAt(x, y);
    }

    function claimsPress(point) {
        return false;
    }

    function cursorNear(point) {
        return linkAt(point.x, point.y) !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor;
    }

    function copyText() {
        let text = PreviewView.cleanSelectedText(selectedText);
        if (text === "")
            return "";
        if (linePrefix !== "")
            text = text.split("\n").map(line => linePrefix + line).join("\n");
        return selectionStart === 0 ? copyPrefix + text : text;
    }

    function fullySelected() {
        return selectionStart === 0 && selectionEnd === length;
    }

    function syncAllSelected() {
        syncing = true;
        if (allSelected)
            selectAll();
        else if (fullySelected())
            deselect();
        syncing = false;
    }

    // Selecting inside one block ends the document-wide selection.
    function noteSelectionEdit() {
        if (allSelected && !syncing && !fullySelected())
            host.allSelected = false;
    }

    readOnly: true
    selectByMouse: blockSelection === null
    // A lone text drops its selection with the focus, so what is highlighted
    // is always what Ctrl+C copies.
    persistentSelection: allSelected || blockSelection !== null
    color: Theme.surfaceText
    selectionColor: Theme.primarySelected
    selectedTextColor: Theme.surfaceText
    font.family: Theme.fontFamily

    onAllSelectedChanged: syncAllSelected()
    Component.onDestruction: blockSelection?.remove(edit)
    Component.onCompleted: {
        blockSelection?.add(edit);
        if (allSelected)
            syncAllSelected();
    }
    onSelectionStartChanged: noteSelectionEdit()
    onSelectionEndChanged: noteSelectionEdit()

    // A read-only TextEdit handles Select All and Copy itself: it would select
    // this block alone and copy through Qt's clipboard, past the app's copy path.
    Keys.onPressed: event => {
        if (!host)
            return;
        if (event.matches(StandardKey.SelectAll)) {
            host.selectAll();
            event.accepted = true;
            return;
        }
        if (event.matches(StandardKey.Copy)) {
            host.copySelectionOrAll(blockSelection ? blockSelection.selectedText() : selectedText);
            event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        enabled: edit.host !== null
        onPressed: mouse => edit.host.openMenu(edit, mouse.x, mouse.y, {
            "link": edit.linkAt(mouse.x, mouse.y),
            "selection": edit.blockSelection ? edit.blockSelection.selectedText() : PreviewView.cleanSelectedText(edit.selectedText)
        })
    }
}
