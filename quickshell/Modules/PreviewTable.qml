pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets

Item {
    id: root

    property string path: ""
    property string mime: ""

    property bool loading: false
    property string errorText: ""
    property bool sourceToggle: false
    property var sheets: []
    property int activeSheet: 0
    property var columns: []
    property var rawRows: []
    property var displayRows: []
    property int rowOffset: 0
    property int totalRows: 0
    property bool hasMore: false
    property int sortCol: -1
    property bool sortDesc: false
    property int requestId: 0

    readonly property int pageSize: 500
    readonly property real colWidth: 160

    function load(sheetIdx, offset) {
        const req = ++requestId;
        if (path === "") {
            columns = [];
            rawRows = [];
            displayRows = [];
            sheets = [];
            return;
        }
        loading = true;
        errorText = "";
        DankMailService.previewAttachmentRich(path, {
            "mime": mime,
            "sheet": sheetIdx,
            "offset": Math.max(0, offset),
            "limit": pageSize
        }, resp => {
            if (!root || req !== root.requestId)
                return;
            root.loading = false;
            if (!resp || resp.error || !resp.result || !resp.result.table) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.columns = [];
                root.rawRows = [];
                root.displayRows = [];
                return;
            }
            const data = resp.result;
            const t = data.table;
            root.sourceToggle = data.sourceToggle === true;
            root.sheets = t.sheets ?? [];
            root.activeSheet = t.activeSheet ?? 0;
            root.columns = t.columns ?? [];
            root.rawRows = t.rows ?? [];
            root.rowOffset = t.rowOffset ?? 0;
            root.totalRows = t.totalRows ?? root.rawRows.length;
            root.hasMore = t.hasMore === true;
            root.sortCol = -1;
            root.sortDesc = false;
            root.displayRows = root.rawRows;
            rowList.positionViewAtBeginning();
        });
    }

    function selectSheet(idx) {
        if (idx >= 0 && idx < sheets.length && idx !== activeSheet)
            load(idx, 0);
    }

    function stepSheet(delta) {
        if (sheets.length <= 1)
            return;
        const next = (activeSheet + delta + sheets.length) % sheets.length;
        load(next, 0);
    }

    function sortBy(colIdx) {
        if (sortCol === colIdx)
            sortDesc = !sortDesc;
        else {
            sortCol = colIdx;
            sortDesc = false;
        }
        const numeric = columns[colIdx]?.numeric === true;
        const copy = rawRows.slice();
        copy.sort((a, b) => {
            const va = String(a[colIdx] ?? "").trim();
            const vb = String(b[colIdx] ?? "").trim();
            if (va === "" && vb === "")
                return 0;
            if (va === "")
                return 1;
            if (vb === "")
                return -1;
            let cmp = 0;
            if (numeric) {
                const na = Number(va);
                const nb = Number(vb);
                if (!Number.isNaN(na) && !Number.isNaN(nb))
                    cmp = na - nb;
                else
                    cmp = va.localeCompare(vb);
            } else {
                cmp = va.localeCompare(vb, undefined, {
                    "sensitivity": "base"
                });
            }
            return sortDesc ? -cmp : cmp;
        });
        displayRows = copy;
    }

    function prevRows() {
        if (rowOffset > 0)
            load(activeSheet, Math.max(0, rowOffset - pageSize));
    }

    function nextRows() {
        if (hasMore)
            load(activeSheet, rowOffset + pageSize);
    }

    function scrollPage(direction) {
        rowList.contentY = Math.max(0, Math.min(Math.max(0, rowList.contentHeight - rowList.height), rowList.contentY + direction * rowList.height * 0.85));
    }

    onPathChanged: load(0, 0)

    Flickable {
        id: sheetTabs

        visible: root.sheets.length > 1
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: visible ? 34 : 0
        contentWidth: sheetRow.implicitWidth
        contentHeight: height
        clip: true

        Row {
            id: sheetRow

            spacing: Theme.spacingXS

            Repeater {
                model: root.sheets

                Rectangle {
                    id: tabChip

                    required property var modelData
                    required property int index

                    readonly property bool selected: index === root.activeSheet

                    height: 28
                    width: tabLabel.implicitWidth + Theme.spacingM * 2
                    radius: Theme.cornerRadiusSmall
                    color: selected ? Theme.primaryContainer : (tabMouse.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer)
                    border.width: 1
                    border.color: selected ? Theme.primary : Theme.outlineVariant

                    StyledText {
                        id: tabLabel

                        anchors.centerIn: parent
                        text: tabChip.modelData.name ?? ""
                        color: tabChip.selected ? Theme.onPrimaryContainer : Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: tabChip.selected ? Font.Medium : Theme.fontWeight
                    }

                    MouseArea {
                        id: tabMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectSheet(tabChip.index)
                    }
                }
            }
        }
    }

    Flickable {
        id: hScroll

        anchors.top: sheetTabs.visible ? sheetTabs.bottom : parent.top
        anchors.topMargin: sheetTabs.visible ? Theme.spacingXS : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footerBar.visible ? footerBar.top : parent.bottom
        anchors.bottomMargin: footerBar.visible ? Theme.spacingXS : 0
        clip: true
        contentWidth: Math.max(width, root.columns.length * root.colWidth + 56)
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        visible: !root.loading && root.errorText === ""

        Rectangle {
            id: headerBg

            width: hScroll.contentWidth
            height: 32
            color: Theme.surfaceContainerHigh
            radius: Theme.cornerRadiusSmall

            Row {
                anchors.fill: parent

                StyledText {
                    width: 56
                    height: parent.height
                    text: "#"
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                Repeater {
                    model: root.columns

                    Rectangle {
                        id: colHead

                        required property var modelData
                        required property int index

                        width: root.colWidth
                        height: parent.height
                        color: colMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.spacingS
                            anchors.rightMargin: Theme.spacingS
                            spacing: Theme.spacingXS

                            StyledText {
                                Layout.fillWidth: true
                                text: colHead.modelData.name ?? ""
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                horizontalAlignment: colHead.modelData.numeric ? Text.AlignRight : Text.AlignLeft
                            }

                            DankIcon {
                                visible: root.sortCol === colHead.index
                                name: root.sortDesc ? "arrow_downward" : "arrow_upward"
                                size: Theme.iconSizeSmall
                                color: Theme.primary
                            }
                        }

                        MouseArea {
                            id: colMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.sortBy(colHead.index)
                        }
                    }
                }
            }
        }

        DankListView {
            id: rowList

            anchors.top: headerBg.bottom
            anchors.topMargin: 2
            anchors.left: parent.left
            width: hScroll.contentWidth
            anchors.bottom: parent.bottom
            clip: true
            model: root.displayRows

            delegate: Rectangle {
                id: dataRow

                required property var modelData
                required property int index

                width: hScroll.contentWidth
                height: 30
                color: index % 2 === 0 ? "transparent" : Theme.surfaceContainer

                Row {
                    anchors.fill: parent

                    StyledText {
                        width: 56
                        height: parent.height
                        text: String(root.rowOffset + dataRow.index + 1)
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        font.family: Theme.monoFontFamily
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    Repeater {
                        model: dataRow.modelData ?? []

                        StyledText {
                            required property string modelData
                            required property int index

                            width: root.colWidth
                            height: parent.height
                            leftPadding: Theme.spacingS
                            rightPadding: Theme.spacingS
                            text: modelData
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeSmall
                            horizontalAlignment: (root.columns[index]?.numeric === true) ? Text.AlignRight : Text.AlignLeft
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        id: footerBar

        visible: root.rowOffset > 0 || root.hasMore || root.totalRows > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingS

        DankActionButton {
            visible: root.rowOffset > 0 || root.hasMore
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.rowOffset > 0
            onClicked: root.prevRows()
        }

        StyledText {
            Layout.fillWidth: true
            text: I18n.tr("Rows %1–%2 of %3 · %4 columns", "attachment preview")
                .arg(root.totalRows === 0 ? 0 : root.rowOffset + 1)
                .arg(root.rowOffset + root.displayRows.length)
                .arg(root.totalRows)
                .arg(root.columns.length)
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        DankActionButton {
            visible: root.rowOffset > 0 || root.hasMore
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.hasMore
            onClicked: root.nextRows()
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
