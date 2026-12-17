import QtQuick
import qs.Commons

// Plain-text wrapper enforcing Text.PlainText so untrusted window titles or
// app names can never be parsed as Qt rich text.
Text {
  textFormat: Text.PlainText
  font.family: Style.font.family
}
