import QtQuick

// The settings panel's Appearance tab: how big things are. The popup size
// sizes every popup and menu the shell opens (Popout.qml and the settings
// window itself), not just the bar's; the bar's size sits beside it
// because "make it bigger" is one question, whichever part it's about.
// Each value persists to a state file Theme.qml watches.
Column {
    id: root
    spacing: 6

    SectionLabel { text: "Size" }
    Txt {
        width: parent.width
        wrapMode: Text.Wrap
        text: "text and icons grow with their size · a menu that runs off the screen wants a smaller menu size"
        color: Qt.alpha(Theme.fg, 0.5)
        bottomPadding: 4
    }
    TweakSlider {
        label: "menus and popups"
        from: 0.8; to: 2.0
        value: Theme.popupUserScale
        isInt: false
        display: v => Math.round(v * 100) + "%"
        // on release: this window is one of the popups it resizes
        live: false
        applyFn: v => Theme.popupUserScale = v
        persistFn: v => Theme.writeState("popup-scale", v)
    }
    // the bar's text, icons and height together (42 = 1×); the number is
    // the height the bar comes out at on this screen
    TweakSlider {
        label: "bar size"
        from: 32; to: 72
        value: Theme.barSize
        display: v => Math.max(Math.round(v), Math.round(26 * Theme.autoScale * v / 42) + Theme.edgeInset + 8) + " px"
        applyFn: v => Theme.barSize = v
        persistFn: v => Theme.writeState("bar-size", v)
    }
}
