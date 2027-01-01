pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.Common
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

Rectangle {
    id: root

    property var blockData: ({})
    property real maxWidth: 600
    property int maxRows: 40
    property bool bordered: true
    property int extraRows: 0
    property bool allSelected: false
    property var blockSelection: null
    property bool blockSelected: false
    property var copyGroup: root

    signal contextMenuRequested(var sourceItem, real mx, real my, string tableTsv)

    readonly property bool highlighted: blockSelected || allSelected
    readonly property int unitLength: 1000
    readonly property var headerCells: blockData?.headers ?? []
    readonly property var bodyRows: (blockData?.rows ?? []).slice(0, maxRows + extraRows)
    readonly property int hiddenRows: (blockData?.rows ?? []).length - bodyRows.length
    readonly property int colCount: {
        let n = headerCells.length;
        for (let i = 0; i < bodyRows.length; i++)
            n = Math.max(n, (bodyRows[i] ?? []).length);
        return Math.max(1, n);
    }
    readonly property real innerWidth: Math.max(1, width - Theme.spacingS * 2)
    readonly property real colGap: Theme.spacingS
    readonly property real minColWidth: 80
    readonly property real colWidth: Math.max(minColWidth, (innerWidth - colGap * Math.max(0, colCount - 1)) / colCount)
    readonly property real tableWidth: colCount * colWidth + colGap * Math.max(0, colCount - 1)
    readonly property bool needsHScroll: tableWidth > innerWidth + 1

    width: maxWidth
    implicitHeight: tblFlick.height + Theme.spacingS * 2 + (hiddenRows > 0 ? moreRows.height : 0)
    height: implicitHeight
    radius: Theme.cornerRadiusSmall
    color: highlighted
        ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.12)
        : (bordered ? Theme.surfaceContainer : Theme.surfaceContainerHigh)
    border.width: bordered || highlighted ? 1 : 0
    border.color: highlighted ? Theme.primary : Theme.outlineVariant
    clip: true

    // A table is selected whole.
    function positionNear(x, y) {
        return Math.round(Math.max(0, Math.min(1, y / Math.max(1, height))) * unitLength);
    }

    function selectBetween(start, end) {
        blockSelected = end > start;
    }

    function wordAt(position) {
        return null;
    }

    function linkNear(x, y) {
        return "";
    }

    function claimsPress(point) {
        return point.y > tblFlick.y + tblCol.height && (hiddenRows > 0 || needsHScroll);
    }

    function cursorNear(point) {
        return hiddenRows > 0 && point.y >= moreRows.y ? Qt.PointingHandCursor : Qt.ArrowCursor;
    }

    function copyText() {
        return blockSelected ? PreviewView.tableToTSV(blockData?.headers ?? [], blockData?.rows ?? []) : "";
    }

    onBlockDataChanged: extraRows = 0
    Component.onCompleted: blockSelection?.add(root)
    Component.onDestruction: blockSelection?.remove(root)

    Flickable {
        id: tblFlick

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.spacingS
        height: tblCol.implicitHeight + (root.needsHScroll ? Theme.spacingS + 6 : 0)
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.needsHScroll
        clip: true
        contentWidth: Math.max(width, root.tableWidth)
        contentHeight: tblCol.implicitHeight

        WheelHandler {
            enabled: root.needsHScroll
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const dx = event.pixelDelta.x !== 0
                    ? event.pixelDelta.x
                    : (event.angleDelta.x !== 0
                        ? event.angleDelta.x / 2
                        : ((event.modifiers & Qt.ShiftModifier) ? event.angleDelta.y / 2 : 0));
                if (dx === 0) {
                    event.accepted = false;
                    return;
                }
                const maxX = Math.max(0, tblFlick.contentWidth - tblFlick.width);
                tblFlick.contentX = Math.max(0, Math.min(maxX, tblFlick.contentX - dx));
            }
        }

        ScrollBar.horizontal: ScrollBar {
            id: tblHBar

            policy: root.needsHScroll ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            interactive: true
            padding: 0
            contentItem: Rectangle {
                implicitHeight: 5
                radius: 2.5
                color: tblHBar.pressed ? Theme.primary : Theme.outlineVariant
            }
            background: Item {}
        }

        Column {
            id: tblCol

            width: tblFlick.contentWidth
            spacing: Theme.spacingXS

            Row {
                visible: root.headerCells.length > 0
                width: tblCol.width
                spacing: root.colGap

                Repeater {
                    model: root.headerCells

                    StyledText {
                        required property string modelData

                        width: root.colWidth
                        text: modelData
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                }
            }

            Repeater {
                model: root.bodyRows

                Row {
                    id: tRow

                    required property var modelData

                    width: tblCol.width
                    spacing: root.colGap

                    Repeater {
                        model: tRow.modelData ?? []

                        StyledText {
                            required property string modelData

                            width: root.colWidth
                            text: modelData
                            color: Theme.surfaceVariantText
                            font.pixelSize: Theme.fontSizeSmall
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: mouse => {
                const tsv = PreviewView.tableToTSV(root.blockData?.headers ?? [], root.blockData?.rows ?? []);
                root.contextMenuRequested(tblFlick, mouse.x, mouse.y, tsv);
                mouse.accepted = true;
            }
        }
    }

    Item {
        id: moreRows

        visible: root.hiddenRows > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.spacingS
        height: moreLabel.implicitHeight + Theme.spacingXS

        StyledText {
            id: moreLabel

            anchors.left: parent.left
            anchors.bottom: parent.bottom
            text: I18n.tr("Show more rows (%1 hidden)", "attachment preview").arg(root.hiddenRows)
            color: Theme.primary
            font.pixelSize: Theme.fontSizeSmall
        }

        MouseArea {
            anchors.fill: moreLabel
            cursorShape: Qt.PointingHandCursor
            onClicked: root.extraRows += 200
        }
    }
}
