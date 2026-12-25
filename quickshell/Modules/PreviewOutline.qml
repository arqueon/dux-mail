pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets

Rectangle {
    id: root

    property var items: []
    property int baseLevel: 0
    property real minimumWidth: 140
    property real maximumWidth: 250
    property var isCurrent: (item, index) => false

    signal activated(int index, var item)

    width: visible ? Math.min(maximumWidth, Math.max(minimumWidth, (parent?.width ?? 0) * 0.35)) : 0
    color: Theme.surfaceContainer
    radius: Theme.cornerRadiusSmall
    border.width: 1
    border.color: Theme.outlineVariant

    DankListView {
        anchors.fill: parent
        anchors.margins: Theme.spacingXS
        clip: true
        model: root.items
        spacing: 2

        delegate: Rectangle {
            id: row

            required property var modelData
            required property int index

            readonly property bool current: root.isCurrent(modelData, index) === true
            readonly property int depth: Math.max(0, Math.min((modelData.level ?? root.baseLevel) - root.baseLevel, 4))

            width: ListView.view ? ListView.view.width : 0
            height: Math.max(28, label.implicitHeight + Theme.spacingXS * 2)
            radius: Theme.cornerRadiusSmall
            color: current ? Theme.primaryContainer : (mouse.containsMouse ? Theme.surfaceContainerHigh : "transparent")

            StyledText {
                id: label

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Theme.spacingS + row.depth * Theme.spacingM
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.title ?? ""
                color: row.current ? Theme.onPrimaryContainer : Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: row.current ? Font.Medium : Theme.fontWeight
                elide: Text.ElideRight
            }

            MouseArea {
                id: mouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activated(row.index, row.modelData)
            }
        }
    }
}
