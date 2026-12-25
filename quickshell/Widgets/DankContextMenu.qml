pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Common
import qs.Widgets

Popup {
    id: menu

    property var items: []
    property int focusedIndex: -1
    property real minMenuWidth: 180
    property real maxMenuWidth: 320

    modal: false
    focus: true
    padding: Theme.spacingXS
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    z: 1100

    function firstActionIndex() {
        for (let i = 0; i < items.length; i++) {
            const it = items[i];
            if (it && !it.separator && it.enabled !== false)
                return i;
        }
        return -1;
    }

    function stepFocus(delta) {
        if (!items || items.length === 0)
            return;
        let idx = focusedIndex;
        for (let tries = 0; tries < items.length; tries++) {
            idx = (idx + delta + items.length) % items.length;
            const it = items[idx];
            if (it && !it.separator && it.enabled !== false) {
                focusedIndex = idx;
                return;
            }
        }
    }

    function triggerItem(it) {
        if (!it || it.separator || it.enabled === false)
            return;
        const fn = it.action;
        menu.close();
        if (typeof fn === "function")
            fn();
    }

    function resolveHost(targetItem) {
        if (targetItem && targetItem.Window && targetItem.Window.contentItem)
            return targetItem.Window.contentItem;
        if (Window.contentItem)
            return Window.contentItem;
        return menu.parent;
    }

    function openAt(targetItem, localX, localY, menuItems) {
        const list = menuItems || [];
        if (list.length === 0)
            return;
        const host = resolveHost(targetItem);
        if (host && menu.parent !== host)
            menu.parent = host;
        items = list;
        focusedIndex = -1;
        let px = localX;
        let py = localY;
        if (targetItem && host && typeof targetItem.mapToItem === "function") {
            const pt = targetItem.mapToItem(host, localX, localY);
            px = pt.x;
            py = pt.y;
        }
        menu.x = Math.round(px);
        menu.y = Math.round(py);
        open();
        Qt.callLater(() => {
            if (!host)
                return;
            const w = menu.width || minMenuWidth;
            const h = menu.height || 120;
            const maxX = Math.max(Theme.spacingXS, host.width - w - Theme.spacingXS);
            const maxY = Math.max(Theme.spacingXS, host.height - h - Theme.spacingXS);
            menu.x = Math.round(Math.max(Theme.spacingXS, Math.min(maxX, px)));
            menu.y = Math.round(Math.max(Theme.spacingXS, Math.min(maxY, py)));
        });
    }

    function openBelow(targetItem, menuItems, alignRight) {
        if (!targetItem) {
            openAt(null, 0, 0, menuItems);
            return;
        }
        const list = menuItems || [];
        if (list.length === 0)
            return;
        const host = resolveHost(targetItem);
        if (host && menu.parent !== host)
            menu.parent = host;
        items = list;
        focusedIndex = -1;
        let anchorX = 0;
        let anchorY = targetItem.height + 4;
        if (host && typeof targetItem.mapToItem === "function") {
            const pt = targetItem.mapToItem(host, alignRight ? targetItem.width : 0, targetItem.height + 4);
            anchorX = pt.x;
            anchorY = pt.y;
        }
        menu.x = Math.round(alignRight ? Math.max(Theme.spacingXS, anchorX - minMenuWidth) : anchorX);
        menu.y = Math.round(anchorY);
        open();
        Qt.callLater(() => {
            if (!host)
                return;
            const w = menu.width || minMenuWidth;
            const h = menu.height || 120;
            const rawX = alignRight ? (anchorX - w) : anchorX;
            const maxX = Math.max(Theme.spacingXS, host.width - w - Theme.spacingXS);
            let finalY = anchorY;
            if (finalY + h > host.height - Theme.spacingXS && targetItem && typeof targetItem.mapToItem === "function") {
                const topPt = targetItem.mapToItem(host, 0, 0);
                finalY = Math.max(Theme.spacingXS, topPt.y - h - 4);
            }
            menu.x = Math.round(Math.max(Theme.spacingXS, Math.min(maxX, rawX)));
            menu.y = Math.round(Math.max(Theme.spacingXS, Math.min(Math.max(Theme.spacingXS, host.height - h - Theme.spacingXS), finalY)));
        });
    }

    background: Rectangle {
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant
    }

    contentItem: Column {
        id: menuCol

        width: Math.max(menu.minMenuWidth, Math.min(menu.maxMenuWidth, implicitWidth))
        spacing: 2

        Keys.onUpPressed: event => {
            menu.stepFocus(-1);
            event.accepted = true;
        }
        Keys.onDownPressed: event => {
            menu.stepFocus(1);
            event.accepted = true;
        }
        Keys.onReturnPressed: event => {
            if (menu.focusedIndex >= 0 && menu.focusedIndex < menu.items.length)
                menu.triggerItem(menu.items[menu.focusedIndex]);
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (menu.focusedIndex >= 0 && menu.focusedIndex < menu.items.length)
                menu.triggerItem(menu.items[menu.focusedIndex]);
            event.accepted = true;
        }

        Repeater {
            model: menu.items

            Loader {
                id: rowLoader

                required property var modelData
                required property int index

                width: Math.max(menu.minMenuWidth, menuCol.width)
                sourceComponent: modelData && modelData.separator ? sepComp : itemComp

                Component {
                    id: sepComp

                    Item {
                        width: rowLoader.width
                        height: 9

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: Theme.spacingS
                            anchors.rightMargin: Theme.spacingS
                            anchors.verticalCenter: parent.verticalCenter
                            height: 1
                            color: Theme.outlineVariant
                        }
                    }
                }

                Component {
                    id: itemComp

                    Rectangle {
                        id: rowItem

                        readonly property var entry: rowLoader.modelData || ({})
                        readonly property bool isEnabled: entry.enabled !== false
                        readonly property bool isDestructive: entry.destructive === true
                        readonly property bool isFocused: menu.focusedIndex === rowLoader.index

                        width: rowLoader.width
                        implicitWidth: Math.min(menu.maxMenuWidth, rowLayout.implicitWidth + Theme.spacingM * 2)
                        height: entry.sublabel ? 44 : 32
                        radius: Theme.cornerRadiusSmall
                        color: (isEnabled && (rowMouse.containsMouse || isFocused))
                            ? (isDestructive ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14) : Theme.surfaceContainerHighest)
                            : "transparent"

                        RowLayout {
                            id: rowLayout

                            anchors.fill: parent
                            anchors.leftMargin: Theme.spacingS
                            anchors.rightMargin: Theme.spacingS
                            spacing: Theme.spacingS

                            DankIcon {
                                visible: (rowItem.entry.icon || "") !== ""
                                name: rowItem.entry.icon || ""
                                size: 16
                                color: !rowItem.isEnabled
                                    ? Theme.surfaceVariantText
                                    : (rowItem.isDestructive ? Theme.error : (rowItem.entry.checked ? Theme.primary : Theme.surfaceText))
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText {
                                    width: parent.width
                                    text: rowItem.entry.label || ""
                                    color: !rowItem.isEnabled
                                        ? Theme.surfaceVariantText
                                        : (rowItem.isDestructive ? Theme.error : (rowItem.entry.checked ? Theme.primary : Theme.surfaceText))
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: rowItem.entry.checked ? Font.Medium : Theme.fontWeight
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }

                                StyledText {
                                    width: parent.width
                                    visible: (rowItem.entry.sublabel || "") !== ""
                                    text: rowItem.entry.sublabel || ""
                                    color: Theme.surfaceVariantText
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                }
                            }

                            DankIcon {
                                visible: rowItem.entry.checked === true
                                name: "check"
                                size: 15
                                color: Theme.primary
                            }

                            StyledText {
                                visible: (rowItem.entry.shortcut || "") !== ""
                                text: rowItem.entry.shortcut || ""
                                color: Theme.surfaceVariantText
                                font.pixelSize: Theme.fontSizeSmall - 1
                            }
                        }

                        MouseArea {
                            id: rowMouse

                            anchors.fill: parent
                            enabled: rowItem.isEnabled
                            hoverEnabled: true
                            cursorShape: rowItem.isEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onEntered: menu.focusedIndex = rowLoader.index
                            onClicked: menu.triggerItem(rowItem.entry)
                        }
                    }
                }
            }
        }
    }
}
