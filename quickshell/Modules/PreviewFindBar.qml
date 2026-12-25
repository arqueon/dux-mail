import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets

Rectangle {
    id: root

    property string query: ""
    property int matchCount: 0
    property int matchIndex: -1
    property bool compact: false
    property var tooltipHost: null

    readonly property int btnSize: compact ? 24 : 28
    readonly property int btnIconSize: compact ? 15 : 16
    readonly property real gap: Theme.spacingXS

    signal queryEdited(string text)
    signal stepRequested(int delta)
    signal closeRequested

    function focusField() {
        field.forceActiveFocus();
        field.selectAll();
    }

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    implicitHeight: compact ? 32 : 36
    radius: Theme.cornerRadiusSmall
    color: Theme.surfaceContainer

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingS
        anchors.rightMargin: root.gap
        spacing: root.gap

        DankIcon {
            name: "search"
            size: Theme.iconSizeSmall
            color: Theme.surfaceVariantText
        }

        TextInput {
            id: field

            Layout.fillWidth: true
            clip: true
            text: root.query
            color: Theme.surfaceText
            selectionColor: Theme.primarySelected
            selectedTextColor: Theme.surfaceText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            verticalAlignment: TextInput.AlignVCenter
            onTextChanged: root.queryEdited(text)
            Keys.priority: Keys.AfterItem
            Keys.onPressed: event => {
                if (event.modifiers & Qt.AltModifier)
                    return;
                switch (event.key) {
                case Qt.Key_Left:
                case Qt.Key_Right:
                case Qt.Key_Home:
                case Qt.Key_End:
                    event.accepted = true;
                    break;
                }
            }
            Keys.onReturnPressed: event => {
                root.stepRequested((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                event.accepted = true;
            }
            Keys.onEscapePressed: event => {
                root.closeRequested();
                event.accepted = true;
            }
        }

        StyledText {
            visible: root.query !== ""
            text: root.matchCount > 0
                ? `${Math.max(0, root.matchIndex) + 1}/${root.matchCount}`
                : I18n.tr("No matches", "attachment preview")
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
        }

        DankActionButton {
            id: prevBtn
            buttonSize: root.btnSize
            iconSize: root.btnIconSize
            iconName: "keyboard_arrow_up"
            enabled: root.matchCount > 0
            onClicked: root.stepRequested(-1)
            onEntered: root.showTip(prevBtn, I18n.tr("Previous match", "attachment preview"))
            onExited: root.hideTip(prevBtn)
        }

        DankActionButton {
            id: nextBtn
            buttonSize: root.btnSize
            iconSize: root.btnIconSize
            iconName: "keyboard_arrow_down"
            enabled: root.matchCount > 0
            onClicked: root.stepRequested(1)
            onEntered: root.showTip(nextBtn, I18n.tr("Next match", "attachment preview"))
            onExited: root.hideTip(nextBtn)
        }

        DankActionButton {
            id: closeBtn
            buttonSize: root.btnSize
            iconSize: root.btnIconSize
            iconName: "close"
            onClicked: root.closeRequested()
            onEntered: root.showTip(closeBtn, I18n.tr("Close find", "attachment preview"))
            onExited: root.hideTip(closeBtn)
        }
    }
}
