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
    property bool outlineOpen: false
    property bool notesOpen: true

    property bool loading: false
    property string errorText: ""
    property var slides: []
    property int currentSlide: 0
    property int requestId: 0

    readonly property int slideCount: slides.length
    readonly property var activeSlide: (currentSlide >= 0 && currentSlide < slides.length) ? slides[currentSlide] : null
    readonly property bool hasNotes: (activeSlide?.notes ?? "") !== ""
    readonly property bool singleImageSlide: {
        const b = activeSlide?.blocks ?? [];
        return b.length === 1 && b[0].type === "image" && (b[0].src ?? "") !== "";
    }

    function load() {
        const req = ++requestId;
        if (path === "") {
            slides = [];
            currentSlide = 0;
            return;
        }
        loading = true;
        errorText = "";
        DankMailService.previewAttachmentRich(path, {
            "mime": mime
        }, resp => {
            if (!root || req !== root.requestId)
                return;
            root.loading = false;
            if (!resp || resp.error || !resp.result || !resp.result.slides) {
                root.errorText = resp?.error ?? I18n.tr("Could not preview this file", "attachment preview");
                root.slides = [];
                return;
            }
            root.slides = resp.result.slides.items ?? [];
            root.currentSlide = 0;
        });
    }

    function goToSlide(idx) {
        if (slides.length === 0)
            return;
        currentSlide = Math.max(0, Math.min(slides.length - 1, idx));
        slideScroll.contentY = 0;
    }

    function stepSlide(delta) {
        goToSlide(currentSlide + delta);
    }

    function scrollPage(direction) {
        stepSlide(direction);
    }

    onPathChanged: load()

    Rectangle {
        id: slideOutline

        visible: root.outlineOpen && root.slideCount > 0
        anchors.top: parent.top
        anchors.bottom: navBar.top
        anchors.bottomMargin: Theme.spacingS
        anchors.left: parent.left
        width: visible ? Math.min(220, Math.max(130, root.width * 0.35)) : 0
        color: Theme.surfaceContainer
        radius: Theme.cornerRadiusSmall
        border.width: 1
        border.color: Theme.outlineVariant

        DankListView {
            anchors.fill: parent
            anchors.margins: Theme.spacingXS
            clip: true
            model: root.slides
            spacing: 2

            delegate: Rectangle {
                id: sRow

                required property var modelData
                required property int index

                readonly property bool selected: index === root.currentSlide

                width: ListView.view ? ListView.view.width : 0
                height: Math.max(30, sTitle.implicitHeight + Theme.spacingXS * 2)
                radius: Theme.cornerRadiusSmall
                color: selected ? Theme.primaryContainer : (sMouse.containsMouse ? Theme.surfaceContainerHigh : "transparent")

                StyledText {
                    id: sTitle

                    anchors.fill: parent
                    anchors.leftMargin: Theme.spacingS
                    anchors.rightMargin: Theme.spacingS
                    verticalAlignment: Text.AlignVCenter
                    text: `${sRow.index + 1}. ${sRow.modelData.title ?? ""}`
                    color: sRow.selected ? Theme.onPrimaryContainer : Theme.surfaceText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: sRow.selected ? Font.Medium : Theme.fontWeight
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: sMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToSlide(sRow.index)
                }
            }
        }
    }

    Rectangle {
        id: slideCard

        anchors.top: parent.top
        anchors.left: slideOutline.visible ? slideOutline.right : parent.left
        anchors.leftMargin: slideOutline.visible ? Theme.spacingS : 0
        anchors.right: parent.right
        anchors.bottom: notesBox.visible ? notesBox.top : navBar.top
        anchors.bottomMargin: Theme.spacingS
        radius: Theme.cornerRadiusSmall
        color: Theme.surfaceContainer
        border.width: 1
        border.color: Theme.outlineVariant
        visible: !root.loading && root.errorText === "" && root.activeSlide !== null

        Image {
            id: heroSlideImage

            visible: root.singleImageSlide
            anchors.fill: parent
            anchors.margins: Theme.spacingM
            source: visible ? Paths.toFileUrl(root.activeSlide.blocks[0].src) : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
        }

        DankFlickable {
            id: slideScroll

            visible: !root.singleImageSlide
            anchors.fill: parent
            anchors.margins: Theme.spacingM
            clip: true
            contentWidth: width
            contentHeight: slideContent.implicitHeight

            Column {
                id: slideContent

                width: Math.min(1120, slideScroll.width)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.spacingM

                Repeater {
                    model: root.activeSlide?.blocks ?? []

                    Item {
                        id: blk

                        required property var modelData

                        readonly property string bType: modelData.type ?? ""

                        width: slideContent.width
                        height: blkCol.implicitHeight

                        Column {
                            id: blkCol

                            width: parent.width
                            spacing: Theme.spacingXS

                            TextEdit {
                                visible: blk.bType === "heading" || blk.bType === "paragraph"
                                width: parent.width
                                readOnly: true
                                selectByMouse: true
                                textFormat: TextEdit.RichText
                                wrapMode: TextEdit.Wrap
                                text: PreviewView.runsToRichText(blk.modelData.runs, String(Theme.primary))
                                color: Theme.surfaceText
                                font.family: Theme.fontFamily
                                font.pixelSize: blk.bType === "heading" ? Theme.fontSizeLarge + 4 : Theme.fontSizeMedium
                                font.weight: blk.bType === "heading" ? Font.Bold : Theme.fontWeight
                            }

                            Image {
                                visible: blk.bType === "image" && (blk.modelData.src ?? "") !== ""
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width
                                height: status === Image.Ready && sourceSize.width > 0
                                    ? Math.min(Math.max(380, slideScroll.height * 0.85), sourceSize.height * (width / sourceSize.width))
                                    : 0
                                source: visible ? Paths.toFileUrl(blk.modelData.src) : ""
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                            }

                            Rectangle {
                                id: sTblBox

                                readonly property var headerCells: blk.bType === "table" ? (blk.modelData.headers ?? []) : []
                                readonly property var bodyRows: blk.bType === "table" ? (blk.modelData.rows ?? []).slice(0, 25) : []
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

                                visible: blk.bType === "table"
                                width: parent.width
                                height: sTbl.implicitHeight + Theme.spacingS * 2 + (needsHScroll ? Theme.spacingS + 6 : 0)
                                radius: Theme.cornerRadiusSmall
                                color: Theme.surfaceContainerHigh
                                clip: true

                                Flickable {
                                    id: sTblFlick

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: Theme.spacingS
                                    height: sTbl.implicitHeight + (sTblBox.needsHScroll ? Theme.spacingS + 6 : 0)
                                    flickableDirection: Flickable.HorizontalFlick
                                    boundsBehavior: Flickable.StopAtBounds
                                    interactive: sTblBox.needsHScroll
                                    clip: true
                                    contentWidth: Math.max(width, sTblBox.tableWidth)
                                    contentHeight: sTbl.implicitHeight

                                    WheelHandler {
                                        enabled: sTblBox.needsHScroll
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
                                            const maxX = Math.max(0, sTblFlick.contentWidth - sTblFlick.width);
                                            sTblFlick.contentX = Math.max(0, Math.min(maxX, sTblFlick.contentX - dx));
                                        }
                                    }

                                    ScrollBar.horizontal: ScrollBar {
                                        id: sTblHBar

                                        policy: sTblBox.needsHScroll ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                                        interactive: true
                                        padding: 0
                                        contentItem: Rectangle {
                                            implicitHeight: 5
                                            radius: 2.5
                                            color: sTblHBar.pressed ? Theme.primary : Theme.outlineVariant
                                        }
                                        background: Item {}
                                    }

                                    Column {
                                        id: sTbl

                                        width: sTblFlick.contentWidth
                                        spacing: Theme.spacingXS

                                        Row {
                                            visible: sTblBox.headerCells.length > 0
                                            width: sTbl.width
                                            spacing: sTblBox.colGap

                                            Repeater {
                                                model: sTblBox.headerCells

                                                StyledText {
                                                    required property string modelData

                                                    width: sTblBox.colWidth
                                                    text: modelData
                                                    color: Theme.surfaceText
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    font.weight: Font.Bold
                                                    wrapMode: Text.Wrap
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: sTblBox.bodyRows

                                            Row {
                                                id: stRow

                                                required property var modelData
                                                width: sTbl.width
                                                spacing: sTblBox.colGap

                                                Repeater {
                                                    model: stRow.modelData ?? []

                                                    StyledText {
                                                        required property string modelData

                                                        width: sTblBox.colWidth
                                                        text: modelData
                                                        color: Theme.surfaceVariantText
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: notesBox

        visible: root.notesOpen && root.hasNotes
        anchors.left: slideCard.left
        anchors.right: slideCard.right
        anchors.bottom: navBar.top
        anchors.bottomMargin: Theme.spacingS
        height: visible ? Math.min(110, notesEdit.implicitHeight + Theme.spacingM * 2 + 18) : 0
        radius: Theme.cornerRadiusSmall
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant

        Column {
            anchors.fill: parent
            anchors.margins: Theme.spacingS
            spacing: Theme.spacingXS

            StyledText {
                text: I18n.tr("Speaker notes", "attachment preview")
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
            }

            DankFlickable {
                width: parent.width
                height: Math.max(20, parent.height - 20)
                clip: true
                contentWidth: width
                contentHeight: notesEdit.implicitHeight

                TextEdit {
                    id: notesEdit

                    width: parent.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    text: root.activeSlide?.notes ?? ""
                    color: Theme.surfaceText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                }
            }
        }
    }

    RowLayout {
        id: navBar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingXS

        DankActionButton {
            visible: root.width >= 320
            buttonSize: 28
            iconSize: 16
            iconName: "first_page"
            enabled: root.currentSlide > 0
            onClicked: root.goToSlide(0)
        }

        DankActionButton {
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_left"
            enabled: root.currentSlide > 0
            onClicked: root.stepSlide(-1)
        }

        StyledText {
            Layout.fillWidth: true
            text: root.slideCount > 0
                ? (root.width < 320
                    ? `${root.currentSlide + 1} / ${root.slideCount}`
                    : I18n.tr("Slide %1 of %2", "attachment preview").arg(root.currentSlide + 1).arg(root.slideCount))
                : ""
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        DankActionButton {
            visible: root.hasNotes
            buttonSize: 28
            iconSize: 16
            iconName: "sticky_note_2"
            onClicked: root.notesOpen = !root.notesOpen
        }

        DankActionButton {
            buttonSize: 28
            iconSize: 16
            iconName: "chevron_right"
            enabled: root.currentSlide < root.slideCount - 1
            onClicked: root.stepSlide(1)
        }

        DankActionButton {
            visible: root.width >= 320
            buttonSize: 28
            iconSize: 16
            iconName: "last_page"
            enabled: root.currentSlide < root.slideCount - 1
            onClicked: root.goToSlide(root.slideCount - 1)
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
