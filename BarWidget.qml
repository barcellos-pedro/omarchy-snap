import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Layouts.js" as Layouts

BarWidget {
  id: root
  moduleName: "io.github.barcellos-pedro.snap"
  implicitWidth: root.vertical ? root.barSize : button.implicitWidth
  implicitHeight: root.vertical ? Math.max(root.barSize, button.implicitHeight) : root.barSize

  property bool popupOpen: false
  property string activeTab: "groups" // "groups" | "settings"

  readonly property var snapService: bar && bar.shell ? bar.shell.serviceFor("io.github.barcellos-pedro.snap") : null
  readonly property var groups: snapService ? snapService.snapGroups : []
  readonly property int groupCount: groups.length

  function close() {
    popupOpen = false
  }

  function occupiedMapForGroup(group) {
    var map = ({})
    if (!group || !Array.isArray(group.slots)) return map
    for (var i = 0; i < group.slots.length; i++) {
      map[group.slots[i].zoneIndex] = true
    }
    return map
  }

  function summaryNamesForGroup(group) {
    if (!group || !Array.isArray(group.slots)) return ""
    var names = []
    for (var i = 0; i < group.slots.length; i++) {
      var s = group.slots[i]
      names.push(s.className || s.title || "Window")
    }
    return names.join(" · ")
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.vertical && root.groupCount > 0
      ? ("󰕰 " + Commons.I18n.formatNumber(root.groupCount))
      : "󰕰"
    active: root.popupOpen
    tooltipText: root.groupCount > 0
      ? strings.tn("widget.tooltip.groups", root.groupCount).arg(Commons.I18n.formatNumber(root.groupCount))
      : strings.t("widget.tooltip")

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.popupOpen = false
        if (root.bar && root.bar.shell) {
          root.bar.shell.toggle("io.github.barcellos-pedro.snap", JSON.stringify({ mode: "flyout" }))
        }
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(380))
    contentHeight: popup.fittedContentHeight(cardColumn.implicitHeight)

    Column {
      id: cardColumn
      width: parent.width
      spacing: Style.space(10)

      // Header + Tabs
      Row {
        width: parent.width
        spacing: Style.space(8)

        PlainText {
          id: titleLbl
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("popup.title")
          color: Commons.Color.popups.text
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Item { width: Math.max(Style.space(8), parent.width - titleLbl.implicitWidth - tabsRow.implicitWidth - Style.space(16)); height: 1 }

        Row {
          id: tabsRow
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "groups", label: strings.t("popup.tab.groups") },
              { id: "settings", label: strings.t("popup.tab.settings") }
            ]

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: root.activeTab === modelData.id
              width: tabLabel.implicitWidth + Style.space(20)
              height: Style.space(26)
              radius: Math.max(3, Style.cornerRadius - 3)
              color: selected
                ? Commons.Color.menu.selectedBackground
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

              PlainText {
                id: tabLabel
                anchors.centerIn: parent
                text: modelData.label
                color: selected ? Commons.Color.menu.selectedText : Commons.Color.popups.text
                font.pixelSize: Style.font.caption
                font.bold: selected
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activeTab = modelData.id
              }
            }
          }
        }
      }

      // ===================================================== GROUPS TAB
      Column {
        visible: root.activeTab === "groups"
        width: parent.width
        spacing: Style.space(8)

        // Quick Actions
        Row {
          id: quickActionsRow
          width: parent.width
          spacing: Style.space(8)

          readonly property real flyoutMinW: flyoutBtnLbl.implicitWidth + Style.space(24)
          readonly property real unsnapMinW: unsnapBtnLbl.implicitWidth + Style.space(24)
          readonly property real availW: Math.max(120, width - spacing)
          readonly property real totalMinW: Math.max(1, flyoutMinW + unsnapMinW)
          readonly property real flyoutW: Math.floor(availW * (flyoutMinW / totalMinW))
          readonly property real unsnapW: availW - flyoutW

          Rectangle {
            width: quickActionsRow.flyoutW
            height: Style.space(32)
            radius: Math.max(4, Style.cornerRadius - 2)
            color: Commons.Color.menu.selectedBackground

            PlainText {
              id: flyoutBtnLbl
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: strings.t("popup.openFlyout")
              color: Commons.Color.menu.selectedText
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.popupOpen = false
                if (root.bar && root.bar.shell) {
                  root.bar.shell.summon("io.github.barcellos-pedro.snap", JSON.stringify({ mode: "flyout" }))
                }
              }
            }
          }

          Rectangle {
            width: quickActionsRow.unsnapW
            height: Style.space(32)
            radius: Math.max(4, Style.cornerRadius - 2)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)

            PlainText {
              id: unsnapBtnLbl
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: strings.t("popup.unsnapActive")
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.snapService) root.snapService.unsnapWindow("")
              }
            }
          }
        }

        // Empty state
        Column {
          visible: root.groupCount === 0
          width: parent.width
          spacing: Style.space(4)
          topPadding: Style.space(8)
          bottomPadding: Style.space(8)

          PlainText {
            width: parent.width
            text: strings.t("popup.noGroups")
            color: Commons.Color.popups.text
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
          }

          PlainText {
            width: parent.width
            text: strings.t("popup.noGroupsHint")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }
        }

        // Active Snap Groups list
        Repeater {
          model: root.groups.length

          delegate: Rectangle {
            id: groupCard
            required property int index
            readonly property var grp: root.groups[index]
            readonly property var grpLayout: Layouts.resolveLayout(grp.layoutId)

            width: cardColumn.width
            height: groupRow.implicitHeight + Style.space(16)
            radius: Math.max(4, Style.cornerRadius - 2)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.menu.border.r, Commons.Color.menu.border.g, Commons.Color.menu.border.b, 0.3)

            Row {
              id: groupRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(8)
              spacing: Style.space(10)

              LayoutPreview {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(48)
                height: Style.space(30)
                layout: groupCard.grpLayout
                occupiedZones: root.occupiedMapForGroup(groupCard.grp)
                interactive: false
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(58)
                spacing: Style.space(4)

                Row {
                  width: parent.width
                  spacing: Style.space(6)

                  PlainText {
                    text: strings.t(groupCard.grpLayout.nameKey)
                    color: Commons.Color.popups.text
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }

                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: strings.t("popup.group.workspace").arg(Commons.I18n.formatNumber(groupCard.grp.workspaceId))
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
                    font.pixelSize: Style.font.caption
                  }
                }

                PlainText {
                  width: parent.width
                  text: root.summaryNamesForGroup(groupCard.grp)
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }

                Row {
                  spacing: Style.space(6)

                  Rectangle {
                    width: focusLbl.implicitWidth + Style.space(12)
                    height: Style.space(22)
                    radius: Math.max(3, Style.cornerRadius - 3)
                    color: Commons.Color.menu.selectedBackground

                    PlainText {
                      id: focusLbl
                      anchors.centerIn: parent
                      text: strings.t("popup.group.restore")
                      color: Commons.Color.menu.selectedText
                      font.pixelSize: Style.font.caption
                      font.bold: true
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        if (root.snapService) root.snapService.restoreGroup(groupCard.grp.id)
                        root.popupOpen = false
                      }
                    }
                  }

                  Rectangle {
                    width: tileLbl.implicitWidth + Style.space(12)
                    height: Style.space(22)
                    radius: Math.max(3, Style.cornerRadius - 3)
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)

                    PlainText {
                      id: tileLbl
                      anchors.centerIn: parent
                      text: strings.t("popup.group.tileAll")
                      color: Commons.Color.popups.text
                      font.pixelSize: Style.font.caption
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        if (root.snapService) root.snapService.tileGroup(groupCard.grp.id)
                      }
                    }
                  }

                  Rectangle {
                    width: ungrpLbl.implicitWidth + Style.space(12)
                    height: Style.space(22)
                    radius: Math.max(3, Style.cornerRadius - 3)
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)

                    PlainText {
                      id: ungrpLbl
                      anchors.centerIn: parent
                      text: strings.t("popup.group.ungroup")
                      color: Commons.Color.popups.text
                      font.pixelSize: Style.font.caption
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        if (root.snapService) root.snapService.ungroup(groupCard.grp.id)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // ===================================================== SETTINGS TAB
      Column {
        visible: root.activeTab === "settings"
        width: parent.width
        spacing: Style.space(10)

        // Drag to Edge toggle
        Row {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: parent.width - Style.space(52)
            spacing: Style.space(2)

            PlainText {
              text: strings.t("settings.dragToSnap")
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.body
              font.bold: true
            }
            PlainText {
              width: parent.width
              text: strings.t("settings.dragToSnapDesc")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          ToggleSwitch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.snapService ? root.snapService.dragToSnapEnabled : true
            onToggled: if (root.snapService) root.snapService.setSetting("dragToSnapEnabled", !root.snapService.dragToSnapEnabled)
          }
        }

        // Snap Assist toggle
        Row {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: parent.width - Style.space(52)
            spacing: Style.space(2)

            PlainText {
              text: strings.t("settings.snapAssist")
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.body
              font.bold: true
            }
            PlainText {
              width: parent.width
              text: strings.t("settings.snapAssistDesc")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          ToggleSwitch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.snapService ? root.snapService.snapAssistEnabled : true
            onToggled: if (root.snapService) root.snapService.setSetting("snapAssistEnabled", !root.snapService.snapAssistEnabled)
          }
        }

        // Snap Bar toggle
        Row {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: parent.width - Style.space(52)
            spacing: Style.space(2)

            PlainText {
              text: strings.t("settings.snapBar")
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.body
              font.bold: true
            }
            PlainText {
              width: parent.width
              text: strings.t("settings.snapBarDesc")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          ToggleSwitch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.snapService ? root.snapService.snapBarEnabled : true
            onToggled: if (root.snapService) root.snapService.setSetting("snapBarEnabled", !root.snapService.snapBarEnabled)
          }
        }

        // Snap Groups toggle
        Row {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: parent.width - Style.space(52)
            spacing: Style.space(2)

            PlainText {
              text: strings.t("settings.snapGroups")
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.body
              font.bold: true
            }
            PlainText {
              width: parent.width
              text: strings.t("settings.snapGroupsDesc")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          ToggleSwitch {
            anchors.verticalCenter: parent.verticalCenter
            checked: root.snapService ? root.snapService.snapGroupsEnabled : true
            onToggled: if (root.snapService) root.snapService.setSetting("snapGroupsEnabled", !root.snapService.snapGroupsEnabled)
          }
        }

        // Gap mode selector
        Column {
          width: parent.width
          spacing: Style.space(6)

          PlainText {
            text: strings.t("settings.gapMode")
            color: Commons.Color.popups.text
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              model: [
                { id: "hyprland", label: strings.t("settings.gapMode.hyprland") },
                { id: "custom", label: strings.t("settings.gapMode.custom") }
              ]

              delegate: Rectangle {
                required property var modelData
                readonly property bool isMode: (root.snapService ? root.snapService.gapMode : "hyprland") === modelData.id
                width: Math.floor((cardColumn.width - Style.space(6)) / 2)
                height: Style.space(28)
                radius: Math.max(4, Style.cornerRadius - 2)
                color: isMode
                  ? Commons.Color.menu.selectedBackground
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

                PlainText {
                  anchors.centerIn: parent
                  text: modelData.label
                  color: isMode ? Commons.Color.menu.selectedText : Commons.Color.popups.text
                  font.pixelSize: Style.font.caption
                  font.bold: isMode
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: if (root.snapService) root.snapService.setSetting("gapMode", modelData.id)
                }
              }
            }
          }

          // Custom gap stepper
          Row {
            visible: root.snapService && root.snapService.gapMode === "custom"
            width: parent.width
            spacing: Style.space(8)

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("settings.customGap")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.78)
              font.pixelSize: Style.font.caption
            }

            Item { width: Math.max(Style.space(8), parent.width - Style.space(200)); height: 1 }

            Rectangle {
              width: Style.space(26)
              height: Style.space(24)
              radius: 4
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              PlainText { anchors.centerIn: parent; text: "−"; color: Commons.Color.popups.text; font.pixelSize: Style.font.body }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.snapService) root.snapService.setSetting("customGapPx", root.snapService.customGapPx - 2)
              }
            }

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(32)
              horizontalAlignment: Text.AlignHCenter
              text: Commons.I18n.formatNumber(root.snapService ? root.snapService.customGapPx : 10)
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Rectangle {
              width: Style.space(26)
              height: Style.space(24)
              radius: 4
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              PlainText { anchors.centerIn: parent; text: "+"; color: Commons.Color.popups.text; font.pixelSize: Style.font.body }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.snapService) root.snapService.setSetting("customGapPx", root.snapService.customGapPx + 2)
              }
            }
          }
        }
      }
    }
  }
}
