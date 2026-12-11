/* SurfaceOS installer slideshow (Calamares slideshowAPI 2).
 * Plain QML, no images with baked-in text: everything scales with the
 * window, so nothing is cut off at any resolution or scale factor.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
import QtQuick 2.15
import calamares.slideshow 1.0

Presentation {
    id: presentation

    Timer {
        interval: 8000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    Rectangle {
        anchors.fill: parent
        z: -1
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#2E282D" }
            GradientStop { position: 1.0; color: "#18001A" }
        }
    }

    component Card: Slide {
        id: card
        property string title
        property string body
        anchors.fill: parent

        Column {
            anchors.centerIn: parent
            width: parent.width * 0.8
            spacing: parent.height * 0.05

            Image {
                source: "logo.png"
                anchors.horizontalCenter: parent.horizontalCenter
                height: card.height * 0.25
                width: height
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
            Text {
                width: parent.width
                text: card.title
                color: "#F1DCF2"
                font.pixelSize: Math.max(18, card.height * 0.08)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
            Text {
                width: parent.width
                text: card.body
                color: "#CDBFCB"
                font.pixelSize: Math.max(12, card.height * 0.045)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                lineHeight: 1.2
            }
        }
    }

    Card {
        title: "Installing SurfaceOS"
        body: "This takes a few minutes. Keep the Surface plugged in."
    }
    Card {
        title: "Made for your Surface"
        body: "Touch, pen, Wi-Fi and instant wake are set up for the Surface Pro 7 and Surface Laptop 3."
    }
    Card {
        title: "SurfaceOS or Windows"
        body: "After the restart, tap SurfaceOS or Windows in the boot menu. Windows stays exactly as it is."
    }
    Card {
        title: "First start"
        body: "Google setup runs first. Then open Surface Center to pick your home screen and check for updates."
    }
    Card {
        title: "Built on BlissOS"
        body: "SurfaceOS is BlissOS with Surface drivers, Google apps and tuning. Support the project at blissos.org."
    }

    function onActivate() { presentation.currentSlide = 0 }
    function onLeave() { }
}
