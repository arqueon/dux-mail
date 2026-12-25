pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtMultimedia
import qs.Common
import qs.Widgets
import "../Common/PreviewView.js" as PreviewView

Item {
    id: root

    property url source: ""
    property bool isAudio: false
    property string title: ""
    property real volume: 0.8
    property bool muted: false
    property bool autoPlay: true
    property var tooltipHost: null

    function showTip(item, text) {
        if (tooltipHost && typeof tooltipHost.show === "function")
            tooltipHost.show(item, text, "bottom");
    }

    function hideTip(item) {
        if (tooltipHost && typeof tooltipHost.hide === "function")
            tooltipHost.hide(item);
    }

    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property int duration: player.duration
    readonly property int position: player.position
    readonly property bool failed: player.error !== MediaPlayer.NoError
    readonly property string errorText: player.errorString

    signal volumeEdited(real nextVolume)
    signal mutedEdited(bool nextMuted)

    function togglePlay() {
        if (player.playbackState === MediaPlayer.PlayingState)
            player.pause();
        else
            player.play();
    }

    function seekBy(deltaMs) {
        if (player.duration <= 0)
            return;
        const next = Math.max(0, Math.min(player.duration, player.position + deltaMs));
        player.position = next;
    }

    function stopPlayback() {
        player.stop();
    }

    function pausePlayback() {
        if (player.playbackState === MediaPlayer.PlayingState)
            player.pause();
    }

    onSourceChanged: {
        if (String(source) === "") {
            player.stop();
            return;
        }
        player.source = source;
        if (autoPlay)
            player.play();
    }

    Component.onDestruction: player.stop()

    AudioOutput {
        id: audioOut

        volume: root.volume
        muted: root.muted
    }

    MediaPlayer {
        id: player

        audioOutput: audioOut
        videoOutput: root.isAudio ? null : videoOut
    }

    Item {
        id: stage

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: transport.top
        anchors.bottomMargin: Theme.spacingM

        VideoOutput {
            id: videoOut

            anchors.fill: parent
            visible: !root.isAudio
            fillMode: VideoOutput.PreserveAspectFit
        }

        Column {
            anchors.centerIn: parent
            visible: root.isAudio
            spacing: Theme.spacingM

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.height < 220 ? 56 : 88
                height: width
                radius: Theme.cornerRadiusLarge
                color: Theme.surfaceContainerHigh

                DankIcon {
                    anchors.centerIn: parent
                    name: root.playing ? "graphic_eq" : "music_note"
                    size: root.height < 220 ? 28 : 44
                    color: Theme.primary
                }
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(440, root.width - Theme.spacingXL * 2)
                text: root.title
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: root.togglePlay()
        }
    }

    RowLayout {
        id: transport

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingS

        DankActionButton {
            id: playPauseBtn
            buttonSize: 30
            iconSize: 18
            iconName: root.playing ? "pause" : "play_arrow"
            onClicked: root.togglePlay()
            onEntered: root.showTip(playPauseBtn, root.playing ? I18n.tr("Pause", "attachment preview") : I18n.tr("Play", "attachment preview"))
            onExited: root.hideTip(playPauseBtn)
        }

        StyledText {
            text: PreviewView.formatTime(root.position)
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            font.family: Theme.monoFontFamily
        }

        Item {
            id: seekTrack

            Layout.fillWidth: true
            Layout.preferredHeight: 24

            readonly property real ratio: root.duration > 0 ? Math.max(0, Math.min(1, root.position / root.duration)) : 0

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                height: 4
                radius: 2
                color: Theme.surfaceContainerHighest

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    width: parent.width * seekTrack.ratio
                    radius: 2
                    color: Theme.primary
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(parent.width - width, parent.width * seekTrack.ratio - width / 2))
                width: 12
                height: 12
                radius: 6
                color: Theme.primary
                visible: root.duration > 0
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.duration > 0
                cursorShape: Qt.PointingHandCursor
                function seekAt(mx) {
                    const frac = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                    player.position = Math.round(frac * root.duration);
                }
                onPressed: mouse => seekAt(mouse.x)
                onPositionChanged: mouse => {
                    if (pressed)
                        seekAt(mouse.x);
                }
            }
        }

        StyledText {
            text: PreviewView.formatTime(root.duration)
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            font.family: Theme.monoFontFamily
        }

        DankActionButton {
            id: muteBtn
            buttonSize: 30
            iconSize: 18
            iconName: root.muted || root.volume <= 0 ? "volume_off" : "volume_up"
            onClicked: root.mutedEdited(!root.muted)
            onEntered: root.showTip(muteBtn, root.muted ? I18n.tr("Unmute", "attachment preview") : I18n.tr("Mute", "attachment preview"))
            onExited: root.hideTip(muteBtn)
        }

        Item {
            id: volTrack

            visible: root.width >= 380
            Layout.preferredWidth: 84
            Layout.preferredHeight: 24

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                height: 4
                radius: 2
                color: Theme.surfaceContainerHighest

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    width: parent.width * Math.max(0, Math.min(1, root.volume))
                    radius: 2
                    color: Theme.primary
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function setAt(mx) {
                    root.volumeEdited(Math.max(0, Math.min(1, mx / Math.max(1, width))));
                }
                onPressed: mouse => setAt(mouse.x)
                onPositionChanged: mouse => {
                    if (pressed)
                        setAt(mouse.x);
                }
            }
        }
    }
}
