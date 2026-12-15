import QtQuick
import qs.Common
import qs.Widgets
import "../Common/AttachInput.js" as AttachInput

// Drop target for attachments: local files from any file manager or the
// browser's downloads. Web links are not fetched; skipped reports them.
DropArea {
    id: root

    signal filesDropped(var paths)
    signal linksSkipped(int count)

    keys: ["text/uri-list"]

    onDropped: drop => {
        if (!drop.hasUrls)
            return;
        const urls = [];
        for (let i = 0; i < drop.urls.length; i++)
            urls.push(String(drop.urls[i]));
        const res = AttachInput.droppedFiles(urls);
        if (res.paths.length > 0) {
            drop.acceptProposedAction();
            root.filesDropped(res.paths);
        }
        if (res.skipped > 0)
            root.linksSkipped(res.skipped);
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: Theme.spacingS
        visible: root.containsDrag
        radius: Theme.cornerRadius
        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.10)
        border.color: Theme.primary
        border.width: 2

        Column {
            anchors.centerIn: parent
            spacing: Theme.spacingS

            DankIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "attach_file"
                size: 32
                color: Theme.primary
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.tr("Drop to attach", "compose")
                color: Theme.primary
                font.pixelSize: Theme.fontSizeLarge
            }
        }
    }
}
