pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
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
    property var tooltipHost: null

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
    property bool scanCapped: false
    property bool allSelected: false

    readonly property int pageSize: 500
    readonly property real colWidth: 160
    readonly property real indexWidth: 56
    readonly property real headerHeight: 34
    readonly property real rowHeight: 30
    readonly property real tableWidth: Math.max(width, columns.length * colWidth + indexWidth)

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
        sourceToggle = false;
        sheets = [];
        activeSheet = 0;
        columns = [];
        rawRows = [];
        displayRows = [];
        rowOffset = 0;
        totalRows = 0;
        hasMore = false;
        scanCapped = false;
        sortCol = -1;
        sortDesc = false;
        allSelected = false;
    }

    function load(sheetIdx, offset, keepView) {
        const req = ++requestId;
        allSelected = false;
        if (path === "") {
            loading = false;
            errorText = "";
            clearFile();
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
                root.clearFile();
                return;
            }
            const data = resp.result;
            const t = data.table;
            const keep = keepView === true && (t.columns ?? []).length === root.columns.length;
            const scrollX = hScroll.contentX;
            const scrollY = rowList.contentY - rowList.originY;
            root.sourceToggle = data.sourceToggle === true;
            root.sheets = t.sheets ?? [];
            root.activeSheet = t.activeSheet ?? 0;
            root.columns = t.columns ?? [];
            root.rawRows = t.rows ?? [];
            root.rowOffset = t.rowOffset ?? 0;
            root.totalRows = t.totalRows ?? root.rawRows.length;
            root.hasMore = t.hasMore === true;
            root.scanCapped = t.scanCapped === true;
            if (!keep) {
                root.sortCol = -1;
                root.sortDesc = false;
            }
            root.applySort();
            rowList.positionViewAtBeginning();
            hScroll.contentX = keep ? scrollX : 0;
            if (keep) {
                rowList.forceLayout();
                root.scrollRowsTo(rowList.originY + scrollY);
            }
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
        applySort();
    }

    function applySort() {
        const colIdx = sortCol;
        if (colIdx < 0) {
            displayRows = rawRows;
            return;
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
            load(activeSheet, rowOffset + Math.max(1, rawRows.length));
    }

    function scrollPage(direction) {
        scrollRowsTo(rowList.contentY + direction * rowList.height * 0.85);
    }

    function scrollStep(direction) {
        scrollRowsTo(rowList.contentY + direction * rowHeight * 2);
    }

    function scrollRowsTo(y) {
        rowList.cancelFlick();
        rowList.isMomentumActive = false;
        rowList.momentumVelocity = 0;
        const top = rowList.originY;
        rowList.contentY = Math.max(top, Math.min(top + Math.max(0, rowList.contentHeight - rowList.height), y));
    }

    function selectAll() {
        if (columns.length === 0 && displayRows.length === 0)
            return;
        allSelected = true;
    }

    function copyAllText() {
        const tsv = PreviewView.tableToTSV(columns, displayRows, I18n.tr("Column", "attachment preview"));
        if (tsv === "")
            return;
        DankMailService.copyText(tsv);
        copiedNotice(I18n.tr("Copied table (TSV)", "attachment preview"));
    }

    function copySelectionOrAll() {
        copyAllText();
        return true;
    }

    function openCellMenu(targetItem, mx, my, cellText, rowCells) {
        const items = [];
        if (cellText !== undefined && cellText !== null && String(cellText) !== "") {
            items.push({
                "label": I18n.tr("Copy cell", "context menu"),
                "icon": "content_copy",
                "action": () => {
                    DankMailService.copyText(String(cellText));
                    root.copiedNotice(I18n.tr("Copied cell", "attachment preview"));
                }
            });
        }
        if (rowCells && rowCells.length > 0) {
            items.push({
                "label": I18n.tr("Copy row", "context menu"),
                "icon": "view_stream",
                "action": () => {
                    DankMailService.copyText(PreviewView.rowToTSV(rowCells));
                    root.copiedNotice(I18n.tr("Copied row", "attachment preview"));
                }
            });
        }
        if (items.length > 0)
            items.push({ "separator": true });
        items.push({
            "label": I18n.tr("Select all", "context menu"),
            "icon": "select_all",
            "shortcut": "Ctrl+A",
            "action": () => root.selectAll()
        });
        items.push({
            "label": I18n.tr("Copy all text", "context menu"),
            "icon": "table_chart",
            "sublabel": "TSV",
            "action": () => root.copyAllText()
        });
        ctxMenu.openAt(targetItem, mx, my, items);
    }

    onPathChanged: reloadTimer.restart()
    onMimeChanged: reloadTimer.restart()
    onRevisionChanged: load(activeSheet, rowOffset, !loading)

    Timer {
        id: reloadTimer

        interval: 0
        onTriggered: root.load(0, 0)
    }

    DankContextMenu {
        id: ctxMenu
    }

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
                        text: tabChip.modelData.name || I18n.tr("Sheet %1", "attachment preview").arg(tabChip.index + 1)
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
        contentWidth: root.tableWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        visible: !root.loading && root.errorText === ""

        ScrollBar.horizontal: ScrollBar {
            id: tableHBar

            policy: root.tableWidth > hScroll.width + 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            interactive: true
            padding: 0
            contentItem: Rectangle {
                implicitHeight: 5
                radius: 2.5
                color: tableHBar.pressed ? Theme.primary : Theme.outlineVariant
            }
            background: Item {}
        }

        Rectangle {
            id: headerBg

            width: hScroll.contentWidth
            height: root.headerHeight
            color: root.allSelected
                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                : Theme.surfaceContainerHigh
            radius: Theme.cornerRadiusSmall

            Row {
                anchors.fill: parent

                StyledText {
                    width: root.indexWidth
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
                                text: colHead.modelData.name || I18n.tr("Column %1", "attachment preview").arg(colHead.index + 1)
                                color: root.sortCol === colHead.index ? Theme.primary : Theme.surfaceText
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
            anchors.bottomMargin: tableHBar.policy === ScrollBar.AlwaysOn ? 8 : 0
            clip: true
            model: root.displayRows

            delegate: Rectangle {
                id: dataRow

                required property var modelData
                required property int index

                width: hScroll.contentWidth
                height: root.rowHeight
                color: root.allSelected
                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, index % 2 === 0 ? 0.14 : 0.2)
                    : (index % 2 === 0 ? "transparent" : Theme.surfaceContainer)

                Row {
                    anchors.fill: parent

                    StyledText {
                        width: root.indexWidth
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

                        Item {
                            id: cellBox

                            required property string modelData
                            required property int index

                            width: root.colWidth
                            height: dataRow.height

                            StyledText {
                                anchors.fill: parent
                                leftPadding: Theme.spacingS
                                rightPadding: Theme.spacingS
                                text: cellBox.modelData
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeSmall
                                horizontalAlignment: (root.columns[cellBox.index]?.numeric === true) ? Text.AlignRight : Text.AlignLeft
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onPressed: mouse => {
                                    if (mouse.button === Qt.RightButton) {
                                        root.openCellMenu(cellBox, mouse.x, mouse.y, cellBox.modelData, dataRow.modelData);
                                        mouse.accepted = true;
                                    } else {
                                        root.allSelected = false;
                                        mouse.accepted = false;
                                    }
                                }
                            }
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
            id: prevRowsBtn
            visible: root.rowOffset > 0 || root.hasMore
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.rowOffset > 0
            onClicked: root.prevRows()
            onEntered: root.showTip(prevRowsBtn, I18n.tr("Previous rows", "attachment preview"))
            onExited: root.hideTip(prevRowsBtn)
        }

        StyledText {
            Layout.fillWidth: true
            text: (root.scanCapped
                ? I18n.tr("Rows %1–%2 of %3+ · %4 columns", "attachment preview")
                : I18n.tr("Rows %1–%2 of %3 · %4 columns", "attachment preview"))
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
            id: nextRowsBtn
            visible: root.rowOffset > 0 || root.hasMore
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.hasMore
            onClicked: root.nextRows()
            onEntered: root.showTip(nextRowsBtn, I18n.tr("Next rows", "attachment preview"))
            onExited: root.hideTip(nextRowsBtn)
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
