import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets

// Settings: notification buttons, snooze default, chained-action
// policies, and account management. Everything applies live through
// the daemon (settings.set) — no restarts.
FloatingWindow {
    id: modal

    title: I18n.tr("Settings", "settings title")
    implicitWidth: 640
    implicitHeight: 660
    minimumSize: Qt.size(540, 480)
    color: Theme.surface
    visible: false

    signal addAccountRequested

    onVisibleChanged: {
        if (!visible)
            mcpPage.cancelPendingAuth();
    }

    property int currentTab: 0
    property bool settingDefaultMail: false
    property string defaultMailError: ""
    readonly property var s: DankMailService.settingsData

    function show() {
        currentTab = 0;
        defaultMailError = "";
        DankMailService.refreshSettings();
        DankMailService.refreshAccounts();
        DankMailService.refreshStatus();
        DankMailService.refreshMCPStatus();
        DankMailService.refreshDefaultMailStatus();
        DankMailService.refreshExternalTargets();
        visible = true;
    }

    function setAccountExternalApp(accountId, appId) {
        const current = (s && s.externalAppByAccount) ? Object.assign({}, s.externalAppByAccount) : {};
        if (!appId || appId === "default")
            delete current[accountId];
        else
            current[accountId] = appId;
        DankMailService.updateSettings({
            "externalAppByAccount": current
        }, null);
    }

    function setAccountBrowserProfile(accountId, profileId) {
        const current = (s && s.browserProfileByAccount) ? Object.assign({}, s.browserProfileByAccount) : {};
        if (!profileId || profileId === "auto")
            delete current[accountId];
        else
            current[accountId] = profileId;
        DankMailService.updateSettings({
            "browserProfileByAccount": current
        }, null);
    }

    function openAccountExternalAppMenu(anchorItem, accountId) {
        const apps = (DankMailService.externalTargets && DankMailService.externalTargets.apps) ? DankMailService.externalTargets.apps : [];
        const override = (s && s.externalAppByAccount && s.externalAppByAccount[accountId]) ? s.externalAppByAccount[accountId] : "";
        const globalName = DankMailService.externalAppName((s && s.externalApp) ? s.externalApp : "browser");
        const items = [
            {
                "label": I18n.tr("Default (%1)", "external open").arg(globalName),
                "icon": "tune",
                "checked": override === "",
                "action": () => modal.setAccountExternalApp(accountId, "default")
            },
            { "separator": true }
        ];
        for (let i = 0; i < apps.length; i++) {
            const app = apps[i];
            items.push({
                "label": app.id === "browser" ? I18n.tr("Browser", "external open") : app.name,
                "icon": app.id === "browser" ? "public" : "mail",
                "checked": override === app.id,
                "action": () => modal.setAccountExternalApp(accountId, app.id)
            });
        }
        settingsMenu.openBelow(anchorItem, items, true);
    }

    function openAccountProfileMenu(anchorItem, accountId) {
        const info = DankMailService.externalAccountInfo(accountId);
        const profiles = (DankMailService.externalTargets && DankMailService.externalTargets.profiles) ? DankMailService.externalTargets.profiles : [];
        const override = (s && s.browserProfileByAccount && s.browserProfileByAccount[accountId]) ? s.browserProfileByAccount[accountId] : "";
        const matched = info ? info.matchedProfile : null;
        const autoSub = matched
            ? `${matched.browserName} · ${matched.profileName}`
            : I18n.tr("System browser", "external open");
        const items = [
            {
                "label": I18n.tr("Auto-match by email", "external open"),
                "sublabel": autoSub,
                "icon": "auto_awesome",
                "checked": override === "",
                "action": () => modal.setAccountBrowserProfile(accountId, "auto")
            },
            {
                "label": I18n.tr("System default browser", "external open"),
                "icon": "open_in_browser",
                "checked": override === "system",
                "action": () => modal.setAccountBrowserProfile(accountId, "system")
            }
        ];
        if (profiles.length > 0) {
            items.push({ "separator": true });
            for (let i = 0; i < profiles.length; i++) {
                const p = profiles[i];
                items.push({
                    "label": `${p.browserName} · ${p.profileName}`,
                    "sublabel": p.email || p.profileDir,
                    "icon": "account_circle",
                    "checked": override === p.id,
                    "action": () => modal.setAccountBrowserProfile(accountId, p.id)
                });
            }
        }
        settingsMenu.openBelow(anchorItem, items, true);
    }

    function showMCP() {
        currentTab = 1;
        DankMailService.refreshMCPStatus();
        DankMailService.refreshAccounts();
        visible = true;
    }

    function showAbout() {
        currentTab = 2;
        DankMailService.refreshStatus();
        DankMailService.refreshAccounts();
        visible = true;
    }

    Shortcut {
        sequence: "Escape"
        enabled: modal.visible
        onActivated: modal.visible = false
    }

    function actionEnabled(key) {
        const list = (s && s.notifyActions) ? s.notifyActions : [];
        return list.indexOf(key) !== -1;
    }

    function toggleAction(key) {
        let list = ((s && s.notifyActions) ? s.notifyActions : []).slice();
        const i = list.indexOf(key);
        if (i !== -1)
            list.splice(i, 1);
        else
            list.push(key);
        DankMailService.updateSettings({
            "notifyActions": list
        }, null);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.spacingXL
        spacing: Theme.spacingL

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingM

            DankIcon {
                name: "settings"
                size: Theme.iconSize
                color: Theme.primary
            }

            StyledText {
                Layout.fillWidth: true
                text: I18n.tr("Settings", "settings title")
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.DemiBold
            }

            DankActionButton {
                id: closeSettingsBtn
                iconName: "close"
                onEntered: settingsTooltip.show(closeSettingsBtn, I18n.tr("Close", "settings title"), "bottom")
                onExited: settingsTooltip.hide(closeSettingsBtn)
                onClicked: modal.visible = false
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingS

            Repeater {
                model: [
                    {
                        "index": 0,
                        "icon": "tune",
                        "label": I18n.tr("General", "settings tab")
                    },
                    {
                        "index": 1,
                        "icon": "smart_toy",
                        "label": I18n.tr("AI / MCP", "settings tab")
                    },
                    {
                        "index": 2,
                        "icon": "info",
                        "label": I18n.tr("About", "settings tab")
                    }
                ]

                delegate: StyledRect {
                    id: tabChip
                    required property var modelData
                    readonly property bool active: modal.currentTab === modelData.index

                    width: tabRow.implicitWidth + Theme.spacingL * 2
                    height: 34
                    radius: 17
                    color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                    Row {
                        id: tabRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        DankIcon {
                            name: tabChip.modelData.icon
                            size: Theme.iconSizeSmall
                            color: tabChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: tabChip.modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: tabChip.active ? Font.DemiBold : Font.Normal
                            color: tabChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    StateLayer {
                        stateColor: Theme.primary
                        cornerRadius: 17
                        onClicked: {
                            modal.currentTab = tabChip.modelData.index;
                            if (modal.currentTab === 1)
                                DankMailService.refreshMCPStatus();
                            else if (modal.currentTab === 2)
                                DankMailService.refreshStatus();
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Theme.outlineMedium
        }

        DankFlickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: modal.currentTab === 0
            contentHeight: settingsColumn.implicitHeight
            clip: true

            ColumnLayout {
                id: settingsColumn
                width: parent.width
                spacing: Theme.spacingL

                // ---- notifications ------------------------------------
                StyledText {
                    text: I18n.tr("Notification buttons", "settings section")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.primary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("Pick the inline actions on new-mail notifications. Most notification servers show at most 3 buttons.", "settings")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                    wrapMode: Text.WordWrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spacingS

                    // Same order as the per-thread action bar in the app.
                    Repeater {
                        model: [
                            {
                                "key": "archive",
                                "label": I18n.tr("Archive", "notify action")
                            },
                            {
                                "key": "trash",
                                "label": I18n.tr("Trash", "notify action")
                            },
                            {
                                "key": "read",
                                "label": I18n.tr("Mark read", "notify action")
                            },
                            {
                                "key": "snooze",
                                "label": I18n.tr("Snooze", "notify action")
                            },
                            {
                                "key": "open",
                                "label": I18n.tr("Open in web", "notify action")
                            }
                        ]

                        delegate: StyledRect {
                            id: actionChip
                            required property var modelData
                            readonly property bool active: modal.actionEnabled(modelData.key)

                            width: chipLabel.implicitWidth + Theme.spacingXL
                            height: 32
                            radius: 16
                            color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                            StyledText {
                                id: chipLabel
                                anchors.centerIn: parent
                                text: actionChip.modelData.label
                                font.pixelSize: Theme.fontSizeSmall
                                color: actionChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                onClicked: modal.toggleAction(actionChip.modelData.key)
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("What the notification's snooze button does:", "settings")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spacingS

                    Repeater {
                        model: [
                            {
                                "key": "hour",
                                "label": I18n.tr("In 1 hour", "snooze")
                            },
                            {
                                "key": "evening",
                                "label": I18n.tr("This evening", "snooze")
                            },
                            {
                                "key": "tomorrow",
                                "label": I18n.tr("Tomorrow", "snooze")
                            },
                            {
                                "key": "laterweek",
                                "label": I18n.tr("Later this week", "snooze")
                            },
                            {
                                "key": "weekend",
                                "label": I18n.tr("This weekend", "snooze")
                            },
                            {
                                "key": "nextweek",
                                "label": I18n.tr("Next week", "snooze")
                            },
                            {
                                "key": "minutes",
                                "label": I18n.tr("Fixed minutes", "snooze")
                            }
                        ]

                        delegate: StyledRect {
                            id: presetChip
                            required property var modelData
                            readonly property bool active: modal.s && modal.s.snoozePreset === modelData.key

                            width: presetChipLabel.implicitWidth + Theme.spacingL
                            height: 30
                            radius: 15
                            color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                            StyledText {
                                id: presetChipLabel
                                anchors.centerIn: parent
                                text: presetChip.modelData.label
                                font.pixelSize: Theme.fontSizeSmall
                                color: presetChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                onClicked: DankMailService.updateSettings({
                                    "snoozePreset": presetChip.modelData.key
                                }, null)
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spacingM
                    visible: modal.s && modal.s.snoozePreset === "minutes"

                    StyledText {
                        text: I18n.tr("Notification snooze duration (minutes)", "settings")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceTextMedium
                    }

                    DankTextField {
                        Layout.preferredWidth: 100
                        text: (modal.s && modal.s.snoozeMinutes) ? String(modal.s.snoozeMinutes) : "60"
                        onAccepted: {
                            const mins = parseInt(text);
                            if (mins > 0)
                                DankMailService.updateSettings({
                                    "snoozeMinutes": mins
                                }, null);
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                }

                // ---- chained actions ----------------------------------
                StyledText {
                    text: I18n.tr("Chained actions", "settings section")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.primary
                }

                Repeater {
                    model: [
                        {
                            "key": "markReadOnPreview",
                            "label": I18n.tr("Opening the preview marks the thread read", "settings")
                        },
                        {
                            "key": "markReadOnReply",
                            "label": I18n.tr("Sending a reply marks the thread read", "settings")
                        },
                        {
                            "key": "markReadOnTrash",
                            "label": I18n.tr("Trashing also marks read", "settings")
                        },
                        {
                            "key": "unarchiveOnStar",
                            "label": I18n.tr("Starring moves the thread back to the inbox", "settings")
                        }
                    ]

                    delegate: RowLayout {
                        id: policyRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.spacingM

                        StyledText {
                            Layout.fillWidth: true
                            text: policyRow.modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            wrapMode: Text.WordWrap
                        }

                        DankToggle {
                            checked: modal.s ? !!modal.s[policyRow.modelData.key] : false
                            onToggled: checked => {
                                const patch = {};
                                patch[policyRow.modelData.key] = checked;
                                DankMailService.updateSettings(patch, null);
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                }

                // ---- sync interval ------------------------------------
                StyledText {
                    text: I18n.tr("Sync interval", "settings section")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.primary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("How often each account is polled for new mail. Shorter is snappier; all options stay well within provider rate limits.", "settings")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                    wrapMode: Text.WordWrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spacingS

                    Repeater {
                        model: [
                            {
                                "value": 30,
                                "label": I18n.tr("30 seconds", "sync interval")
                            },
                            {
                                "value": 60,
                                "label": I18n.tr("1 minute", "sync interval")
                            },
                            {
                                "value": 120,
                                "label": I18n.tr("2 minutes", "sync interval")
                            },
                            {
                                "value": 300,
                                "label": I18n.tr("5 minutes", "sync interval")
                            },
                            {
                                "value": 900,
                                "label": I18n.tr("15 minutes", "sync interval")
                            }
                        ]

                        delegate: StyledRect {
                            id: intervalChip
                            required property var modelData
                            readonly property bool active: (modal.s ? (modal.s.pollSeconds || 60) : 60) === modelData.value

                            width: intervalChipLabel.implicitWidth + Theme.spacingL
                            height: 30
                            radius: 15
                            color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                            StyledText {
                                id: intervalChipLabel
                                anchors.centerIn: parent
                                text: intervalChip.modelData.label
                                font.pixelSize: Theme.fontSizeSmall
                                color: intervalChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                onClicked: DankMailService.updateSettings({
                                    "pollSeconds": intervalChip.modelData.value
                                }, null)
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                }

                // ---- open emails externally ---------------------------
                StyledText {
                    text: I18n.tr("Open emails externally", "settings section")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.primary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("Choose where emails open when you click Open externally. Browser profiles match each account automatically by email, and you can override per account below.", "settings")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                    wrapMode: Text.WordWrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spacingS

                    Repeater {
                        model: (DankMailService.externalTargets && DankMailService.externalTargets.apps && DankMailService.externalTargets.apps.length > 0)
                            ? DankMailService.externalTargets.apps
                            : [{ "id": "browser", "name": "Browser", "kind": "browser", "method": "web" }]

                        delegate: StyledRect {
                            id: extAppChip
                            required property var modelData
                            readonly property bool active: ((modal.s && modal.s.externalApp) ? modal.s.externalApp : "browser") === modelData.id

                            width: extAppRow.implicitWidth + Theme.spacingL
                            height: 32
                            radius: 16
                            color: active ? Theme.primaryContainer : Theme.surfaceContainerHigh

                            RowLayout {
                                id: extAppRow
                                anchors.centerIn: parent
                                spacing: Theme.spacingXS

                                DankIcon {
                                    name: extAppChip.modelData.id === "browser" ? "public" : "mail"
                                    size: 15
                                    color: extAppChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                                }

                                StyledText {
                                    text: extAppChip.modelData.id === "browser" ? I18n.tr("Browser", "external open") : extAppChip.modelData.name
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: extAppChip.active ? Theme.onPrimaryContainer : Theme.surfaceTextMedium
                                }
                            }

                            StateLayer {
                                stateColor: Theme.primary
                                cornerRadius: 16
                                onClicked: DankMailService.updateSettings({
                                    "externalApp": extAppChip.modelData.id
                                }, null)
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                }

                // ---- default mail app ---------------------------------
                ColumnLayout {
                    id: defaultMailCol
                    Layout.fillWidth: true
                    spacing: Theme.spacingXS

                    readonly property var dm: DankMailService.defaultMailStatus
                    readonly property bool isDefaultMail: !!(dm && dm.isDefault)
                    readonly property string currentDefaultId: (dm && dm.desktopId) ? String(dm.desktopId).replace(/\.desktop$/, "") : ""

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spacingS

                        StyledText {
                            Layout.fillWidth: true
                            text: I18n.tr("Default mail app", "settings section")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.DemiBold
                            color: Theme.primary
                        }

                        Rectangle {
                            visible: defaultMailCol.isDefaultMail
                            width: defaultBadgeText.implicitWidth + Theme.spacingM
                            height: 24
                            radius: 12
                            color: Theme.withAlpha(Theme.success, 0.16)

                            StyledText {
                                id: defaultBadgeText
                                anchors.centerIn: parent
                                text: I18n.tr("Default", "settings section")
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.success
                            }
                        }

                        DankButton {
                            visible: !defaultMailCol.isDefaultMail
                            enabled: !modal.settingDefaultMail
                            busy: modal.settingDefaultMail
                            text: I18n.tr("Set as default", "settings section")
                            iconName: "mark_email_read"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingM
                            backgroundColor: Theme.withAlpha(Theme.primary, 0.14)
                            textColor: Theme.primary
                            onClicked: {
                                modal.defaultMailError = "";
                                modal.settingDefaultMail = true;
                                DankMailService.setDefaultMailApp(resp => {
                                    modal.settingDefaultMail = false;
                                    if (resp && resp.error)
                                        modal.defaultMailError = resp.error;
                                });
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceTextMedium
                        wrapMode: Text.WordWrap
                        text: defaultMailCol.isDefaultMail
                            ? I18n.tr("Dux Mail is your default app for mailto: links.", "settings section")
                            : defaultMailCol.currentDefaultId !== ""
                                ? I18n.tr("Currently set to %1. Set Dux Mail as default to open mailto: links directly in the composer.", "settings section").arg(defaultMailCol.currentDefaultId)
                                : I18n.tr("Not set yet. Set Dux Mail as default to open mailto: links directly in the composer.", "settings section")
                    }

                    StyledText {
                        visible: modal.defaultMailError !== ""
                        Layout.fillWidth: true
                        text: modal.defaultMailError
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.error
                        wrapMode: Text.WordWrap
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                }

                // ---- accounts -----------------------------------------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spacingS

                    StyledText {
                        Layout.fillWidth: true
                        text: I18n.tr("Accounts", "settings section")
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.DemiBold
                        color: Theme.primary
                    }

                    DankButton {
                        text: I18n.tr("AI / MCP (Client 2)", "settings section")
                        iconName: "smart_toy"
                        buttonHeight: 28
                        horizontalPadding: Theme.spacingM
                        backgroundColor: Theme.withAlpha(Theme.primary, 0.14)
                        textColor: Theme.primary
                        onClicked: {
                            modal.currentTab = 1;
                            DankMailService.refreshMCPStatus();
                        }
                    }

                    DankActionButton {
                        id: addAccountSettingsBtn
                        iconName: "person_add"
                        onEntered: settingsTooltip.show(addAccountSettingsBtn, I18n.tr("Add account", "header"), "top")
                        onExited: settingsTooltip.hide(addAccountSettingsBtn)
                        onClicked: {
                            modal.visible = false;
                            modal.addAccountRequested();
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: I18n.tr("Desktop mail accounts (Gmail uses Client 1 OAuth). If you also connect AI agents (dmail mcp) to Gmail, configure the separate Client 2 afterwards in the AI / MCP tab.", "settings section")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceTextMedium
                    wrapMode: Text.WordWrap
                }

                Repeater {
                    model: DankMailService.accounts

                    delegate: StyledRect {
                        id: acctRow
                        required property var modelData
                        property bool reauthPending: false
                        property bool resyncPending: false
                        property bool confirmRemove: false
                        Layout.fillWidth: true
                        implicitHeight: accountOuterCol.implicitHeight + Theme.spacingM * 2
                        color: Theme.surfaceContainer

                        ColumnLayout {
                            id: accountOuterCol
                            anchors.fill: parent
                            anchors.margins: Theme.spacingM
                            spacing: Theme.spacingS

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.spacingM

                                Rectangle {
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: DankMailService.accountColor(acctRow.modelData.id)
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: acctRow.modelData.email
                                        elide: Text.ElideMiddle
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Font.DemiBold
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: (acctRow.modelData.type === "gmail" ? I18n.tr("Google (Client 1)", "account status") : acctRow.modelData.type === "microsoft" ? "Microsoft" : "IMAP") + " · " + (acctRow.modelData.needsReauth ? I18n.tr("Sign in required", "account status") : acctRow.modelData.lastError ? I18n.tr("Sync paused", "account status") : I18n.tr("Connected", "account status")) + (acctRow.modelData.unread > 0 ? " · " + acctRow.modelData.unread + " " + I18n.tr("unread", "tray tooltip") : "")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: acctRow.modelData.status === "active" ? Theme.surfaceTextMedium : Theme.warning
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: !!acctRow.modelData.lastSyncAt
                                        text: I18n.tr("Last completed sync: %1", "account status").arg(acctRow.modelData.lastSyncAt ? Qt.formatDateTime(new Date(acctRow.modelData.lastSyncAt), "d MMM HH:mm") : "")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceTextMedium
                                        wrapMode: Text.WordWrap
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: !!acctRow.modelData.lastError
                                        text: acctRow.modelData.syncNotice || acctRow.modelData.authError || acctRow.modelData.lastError || ""
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.warning
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }

                                // Full resync: re-fetches message bodies and attachments metadata.
                                DankActionButton {
                                    id: resyncBtn
                                    enabled: !acctRow.resyncPending
                                    iconName: acctRow.resyncPending ? "hourglass_top" : "sync"
                                    iconColor: acctRow.resyncPending ? Theme.primary : Theme.surfaceTextMedium
                                    onEntered: settingsTooltip.show(resyncBtn, I18n.tr("Full resync account", "account status"), "top")
                                    onExited: settingsTooltip.hide(resyncBtn)
                                    onClicked: {
                                        acctRow.resyncPending = true;
                                        DankMailService.resyncAccount(acctRow.modelData.id, () => {
                                            acctRow.resyncPending = false;
                                        });
                                    }
                                }

                                // Re-run the OAuth consent with the stored client (Gmail & Microsoft).
                                DankActionButton {
                                    id: reauthBtn
                                    visible: acctRow.modelData.type === "gmail" || acctRow.modelData.type === "microsoft" || acctRow.modelData.needsReauth
                                    enabled: !acctRow.reauthPending
                                    iconName: acctRow.reauthPending ? "hourglass_top" : "key"
                                    iconColor: (acctRow.modelData.status === "auth_error" || acctRow.modelData.needsReauth) ? Theme.warning : Theme.surfaceTextMedium
                                    onEntered: settingsTooltip.show(reauthBtn, I18n.tr("Re-authenticate account", "account status"), "top")
                                    onExited: settingsTooltip.hide(reauthBtn)
                                    onClicked: {
                                        acctRow.reauthPending = true;
                                        DankMailService.reauthAccount(acctRow.modelData.id, err => {
                                            acctRow.reauthPending = false;
                                        });
                                    }
                                }

                                DankActionButton {
                                    id: removeAcctBtn
                                    visible: !acctRow.confirmRemove
                                    iconName: "delete"
                                    iconColor: Theme.error
                                    onEntered: settingsTooltip.show(removeAcctBtn, I18n.tr("Remove account", "account status"), "top")
                                    onExited: settingsTooltip.hide(removeAcctBtn)
                                    onClicked: acctRow.confirmRemove = true
                                }

                                RowLayout {
                                    visible: acctRow.confirmRemove
                                    spacing: Theme.spacingXS

                                    StyledRect {
                                        implicitWidth: confirmRmLbl.implicitWidth + Theme.spacingM * 2
                                        implicitHeight: 26
                                        radius: 13
                                        color: Theme.error

                                        StyledText {
                                            id: confirmRmLbl
                                            anchors.centerIn: parent
                                            text: I18n.tr("Remove", "account status")
                                            font.pixelSize: Theme.fontSizeSmall - 1
                                            font.weight: Font.DemiBold
                                            color: Theme.surface
                                        }

                                        StateLayer {
                                            stateColor: Theme.surface
                                            cornerRadius: 13
                                            onClicked: {
                                                acctRow.confirmRemove = false;
                                                DankMailService.removeAccount(acctRow.modelData.id);
                                            }
                                        }
                                    }

                                    StyledRect {
                                        implicitWidth: cancelRmLbl.implicitWidth + Theme.spacingM * 2
                                        implicitHeight: 26
                                        radius: 13
                                        color: Theme.surfaceContainerHigh

                                        StyledText {
                                            id: cancelRmLbl
                                            anchors.centerIn: parent
                                            text: I18n.tr("Cancel", "compose")
                                            font.pixelSize: Theme.fontSizeSmall - 1
                                            color: Theme.surfaceText
                                        }

                                        StateLayer {
                                            stateColor: Theme.primary
                                            cornerRadius: 13
                                            onClicked: acctRow.confirmRemove = false
                                        }
                                    }
                                }
                            }

                            // Per-account external app & browser profile overrides.
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 22
                                spacing: Theme.spacingS

                                StyledRect {
                                    id: acctAppBtn
                                    implicitWidth: acctAppRow.implicitWidth + Theme.spacingM * 2
                                    implicitHeight: 26
                                    radius: 13
                                    color: Theme.surfaceContainerHigh

                                    RowLayout {
                                        id: acctAppRow
                                        anchors.centerIn: parent
                                        spacing: Theme.spacingXS

                                        DankIcon {
                                            name: "open_in_new"
                                            size: 13
                                            color: Theme.surfaceTextMedium
                                        }

                                        StyledText {
                                            readonly property string ov: (modal.s && modal.s.externalAppByAccount && modal.s.externalAppByAccount[acctRow.modelData.id]) ? modal.s.externalAppByAccount[acctRow.modelData.id] : ""
                                            text: ov !== ""
                                                ? I18n.tr("Open in: %1", "external open").arg(DankMailService.externalAppName(ov))
                                                : I18n.tr("Open in: Default", "external open")
                                            font.pixelSize: Theme.fontSizeSmall - 1
                                            color: ov !== "" ? Theme.primary : Theme.surfaceTextMedium
                                        }

                                        DankIcon {
                                            name: "arrow_drop_down"
                                            size: 15
                                            color: Theme.surfaceTextMedium
                                        }
                                    }

                                    StateLayer {
                                        stateColor: Theme.primary
                                        cornerRadius: 13
                                        onClicked: modal.openAccountExternalAppMenu(acctAppBtn, acctRow.modelData.id)
                                    }
                                }

                                StyledRect {
                                    id: acctProfBtn
                                    visible: acctRow.modelData.type !== "imap"
                                    implicitWidth: Math.min(260, acctProfRow.implicitWidth + Theme.spacingM * 2)
                                    implicitHeight: 26
                                    radius: 13
                                    color: Theme.surfaceContainerHigh

                                    RowLayout {
                                        id: acctProfRow
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.spacingS
                                        anchors.rightMargin: Theme.spacingXS
                                        spacing: Theme.spacingXS

                                        DankIcon {
                                            name: "account_circle"
                                            size: 13
                                            color: Theme.surfaceTextMedium
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideMiddle
                                            readonly property string ov: (modal.s && modal.s.browserProfileByAccount && modal.s.browserProfileByAccount[acctRow.modelData.id]) ? modal.s.browserProfileByAccount[acctRow.modelData.id] : ""
                                            readonly property var info: DankMailService.externalAccountInfo(acctRow.modelData.id)
                                            text: {
                                                if (ov === "system")
                                                    return I18n.tr("Profile: System", "external open");
                                                if (ov !== "") {
                                                    const profs = (DankMailService.externalTargets && DankMailService.externalTargets.profiles) ? DankMailService.externalTargets.profiles : [];
                                                    for (let i = 0; i < profs.length; i++) {
                                                        if (profs[i].id === ov)
                                                            return I18n.tr("Profile: %1", "external open").arg(profs[i].profileName);
                                                    }
                                                }
                                                if (info && info.matchedProfile)
                                                    return I18n.tr("Profile: Auto (%1)", "external open").arg(info.matchedProfile.profileName);
                                                return I18n.tr("Profile: Auto", "external open");
                                            }
                                            font.pixelSize: Theme.fontSizeSmall - 1
                                            color: ov !== "" ? Theme.primary : Theme.surfaceTextMedium
                                        }

                                        DankIcon {
                                            name: "arrow_drop_down"
                                            size: 15
                                            color: Theme.surfaceTextMedium
                                        }
                                    }

                                    StateLayer {
                                        stateColor: Theme.primary
                                        cornerRadius: 13
                                        onClicked: modal.openAccountProfileMenu(acctProfBtn, acctRow.modelData.id)
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.outlineLight
                    visible: DankMailService.labelsAvailable
                }

                // ---- labels -------------------------------------------
                LabelSettings {
                    Layout.fillWidth: true
                }
            }
        }

        SettingsMCPPage {
            id: mcpPage
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: modal.currentTab === 1
        }

        SettingsAboutPage {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: modal.currentTab === 2
        }
    }

    DankContextMenu {
        id: settingsMenu
    }

    DankTooltip {
        id: settingsTooltip
    }
}
