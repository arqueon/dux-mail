pragma ComponentBehavior: Bound

import QtQuick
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

        DankFlickable {
            id: slideScroll

            anchors.fill: parent
            anchors.margins: Theme.spacingM
            clip: true
            contentWidth: width
            contentHeight: slideContent.implicitHeight

            Column {
                id: slideContent

                width: Math.min(820, slideScroll.width)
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
                                width: Math.min(parent.width, 640)
                                height: status === Image.Ready ? Math.min(360, sourceSize.height * (width / Math.max(1, sourceSize.width))) : 0
                                source: visible ? Paths.toFileUrl(blk.modelData.src) : ""
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                            }

                            Rectangle {
                                visible: blk.bType === "table"
                                width: parent.width
                                height: sTbl.implicitHeight + Theme.spacingS * 2
                                radius: Theme.cornerRadiusSmall
                                color: Theme.surfaceContainerHigh

                                Column {
                                    id: sTbl

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: Theme.spacingS
                                    spacing: Theme.spacingXS

                                    Row {
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        Repeater {
                                            model: blk.bType === "table" ? (blk.modelData.headers ?? []) : []

                                            StyledText {
                                                required property string modelData
                                                readonly property int colCount: Math.max(1, (blk.modelData.headers ?? []).length)

                                                width: Math.max(60, (sTbl.width - Theme.spacingS * Math.max(0, colCount - 1)) / colCount)
                                                text: modelData
                                                color: Theme.surfaceText
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: Font.Bold
                                                wrapMode: Text.Wrap
                                            }
                                        }
                                    }

                                    Repeater {
                                        model: blk.bType === "table" ? (blk.modelData.rows ?? []).slice(0, 25) : []

                                        Row {
                                            id: stRow

                                            required property var modelData
                                            width: parent.width
                                            spacing: Theme.spacingS

                                            Repeater {
                                                model: stRow.modelData ?? []

                                                StyledText {
                                                    required property string modelData
                                                    readonly property int colCount: Math.max(1, (stRow.modelData ?? []).length)

                                                    width: Math.max(60, (sTbl.width - Theme.spacingS * Math.max(0, colCount - 1)) / colCount)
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
