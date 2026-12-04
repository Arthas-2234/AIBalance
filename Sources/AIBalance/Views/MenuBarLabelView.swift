import SwiftUI
import AppKit

/// macOS 顶部状态栏显示视图
/// 支持 Retina 上下双行（5小时 / 每周）模板图像渲染，标签与百分数分列对齐，自动跟随图钉切换大模型图标
struct MenuBarLabelView: View {
    let manager: BalanceManager

    var body: some View {
        if let dual = manager.menuBarDualQuota {
            Image(nsImage: renderDualLineImage(
                symbolName: manager.menuBarSymbolName,
                topLabel: "5小时",
                topValue: "\(dual.fiveHour)%",
                bottomLabel: "每周",
                bottomValue: "\(dual.weekly)%"
            ))
        } else {
            HStack(spacing: 4) {
                Image(systemName: manager.menuBarSymbolName)
                    .symbolRenderingMode(.hierarchical)

                let text = manager.menuBarDisplayText
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                }
            }
        }
    }

    /// 绘制 22pt 高度的 Retina 模板图像（左图标 + 中标签列 + 右对齐百分数列），自动适配浅色/深色系统菜单栏
    private func renderDualLineImage(
        symbolName: String,
        topLabel: String,
        topValue: String,
        bottomLabel: String,
        bottomValue: String
    ) -> NSImage {
        let labelFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: NSColor.black
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: valueFont,
            .foregroundColor: NSColor.black
        ]

        let topLabelStr = NSAttributedString(string: topLabel, attributes: labelAttrs)
        let botLabelStr = NSAttributedString(string: bottomLabel, attributes: labelAttrs)
        let topValStr = NSAttributedString(string: topValue, attributes: valueAttrs)
        let botValStr = NSAttributedString(string: bottomValue, attributes: valueAttrs)

        let labelColWidth = ceil(max(topLabelStr.size().width, botLabelStr.size().width))
        let valueColWidth = ceil(max(topValStr.size().width, botValStr.size().width))

        let iconWidth: CGFloat = 16
        let iconGap: CGFloat = 4.5
        let colGap: CGFloat = 4.5
        let totalWidth = iconWidth + iconGap + labelColWidth + colGap + valueColWidth + 2
        let totalHeight: CGFloat = 22

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { rect in
            // 1. 绘制左侧平台图标
            let symConfig = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            if let symImg = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(symConfig) {
                let symSize = symImg.size
                let iconY = (rect.height - symSize.height) / 2.0
                let iconX = (iconWidth - symSize.width) / 2.0
                symImg.draw(in: NSRect(x: iconX, y: iconY, width: symSize.width, height: symSize.height))
            }

            // 2. 绘制中间标签列（左对齐）与右侧百分数列（右对齐，保证两行 % 上下严丝合缝）
            let labelX = iconWidth + iconGap
            let valueRightEdge = labelX + labelColWidth + colGap + valueColWidth

            let topY: CGFloat = 11.0
            let botY: CGFloat = 0.0

            topLabelStr.draw(at: NSPoint(x: labelX, y: topY))
            botLabelStr.draw(at: NSPoint(x: labelX, y: botY))

            topValStr.draw(at: NSPoint(x: valueRightEdge - topValStr.size().width, y: topY))
            botValStr.draw(at: NSPoint(x: valueRightEdge - botValStr.size().width, y: botY))
            return true
        }
        image.isTemplate = true
        return image
    }
}
