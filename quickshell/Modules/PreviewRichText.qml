import QtQuick
import qs.Common
import qs.Services
import "../Common/PreviewView.js" as PreviewView

PreviewSelectableText {
    property var runs: []

    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    text: PreviewView.runsToRichText(runs, String(Theme.primary))

    onLinkActivated: link => {
        if (/^(https?|mailto):/i.test(link))
            DankMailService.openExternalUrl(link);
    }
}
