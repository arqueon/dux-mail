import QtQuick
import qs.Common
import qs.Services
import "../Common/PreviewView.js" as PreviewView

TextEdit {
    id: richText

    property var runs: []
    property bool allSelected: false

    signal contextMenuRequested(var sourceItem, real mx, real my, string linkUrl, string selectedPlainText)

    readOnly: true
    selectByMouse: true
    persistentSelection: true
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    text: PreviewView.runsToRichText(runs, String(Theme.primary))
    color: Theme.surfaceText
    selectionColor: Theme.primarySelected
    selectedTextColor: Theme.surfaceText
    font.family: Theme.fontFamily

    onLinkActivated: link => {
        if (/^(https?|mailto):/i.test(link))
            DankMailService.openExternalUrl(link);
    }

    Rectangle {
        z: -1
        anchors.fill: parent
        anchors.margins: -2
        radius: Theme.cornerRadiusSmall
        color: Theme.primarySelected
        opacity: richText.allSelected ? 0.35 : 0
        visible: richText.allSelected
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onPressed: mouse => {
            const link = richText.linkAt(mouse.x, mouse.y) || "";
            const sel = PreviewView.cleanSelectedText(richText.selectedText);
            richText.contextMenuRequested(richText, mouse.x, mouse.y, link, sel);
            mouse.accepted = true;
        }
    }
}
