import SwiftUI
import BookkeepingCore

enum Palette {
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.07, green: 0.08, blue: 0.075, alpha: 1) : UIColor(red: 0.97, green: 0.96, blue: 0.935, alpha: 1) })
    static let card = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.12, green: 0.135, blue: 0.125, alpha: 1) : UIColor(red: 1, green: 0.998, blue: 0.98, alpha: 1) })
    static let ink = Color.primary
    static let sage = Color(red: 0.36, green: 0.48, blue: 0.39)
    static let muted = Color.secondary
    static func tint(_ name: String) -> Color {
        switch name { case "amber": return Color(red: 0.66, green: 0.44, blue: 0.22); case "rose": return Color(red: 0.68, green: 0.39, blue: 0.43); case "blue": return Color(red: 0.33, green: 0.49, blue: 0.60); case "lavender": return Color(red: 0.53, green: 0.43, blue: 0.64); default: return sage }
    }
}

struct PaperCard<Content: View>: View {
    var inset: CGFloat
    var content: Content
    init(inset: CGFloat = 20, @ViewBuilder content: () -> Content) { self.inset = inset; self.content = content() }
    var body: some View { content.padding(inset).frame(maxWidth: .infinity, alignment: .leading).background(Palette.card, in: RoundedRectangle(cornerRadius: 24)).overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.045))).shadow(color: .black.opacity(0.035), radius: 12, x: 0, y: 5) }
}

struct SectionLabel: View {
    var title: String
    var caption: String? = nil
    var body: some View { HStack(alignment: .firstTextBaseline) { Text(title).font(.system(size: 19, weight: .semibold, design: .rounded)); Spacer(); if let caption { Text(caption).font(.caption).foregroundStyle(.secondary) } }.padding(.top, 8) }
}

struct CategoryBadge: View {
    var category: LedgerCategory
    var size: CGFloat = 44
    var body: some View { Image(systemName: category.symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Palette.tint(category.tint)).frame(width: size, height: size).background(Palette.tint(category.tint).opacity(0.1), in: RoundedRectangle(cornerRadius: size * 0.32)) }
}

struct EntryRow: View {
    var entry: Entry
    var category: LedgerCategory
    var showDate = false
    var body: some View {
        HStack(spacing: 13) {
            CategoryBadge(category: category)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.displayTitle).font(.system(size: 15, weight: .medium)).lineLimit(1)
                Text([category.name, BookCalendar.format(entry.paidAt, showDate ? "MM.dd HH:mm" : "HH:mm")].joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text((entry.kind == .expense ? "−" : entry.kind == .transfer ? "" : "+") + Money.text(entry.amount)).font(.system(size: 17, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(entry.kind == .income || entry.kind == .refund ? Palette.sage : Color.primary)
        }.padding(.vertical, 9).contentShape(Rectangle())
    }
}

struct EmptyNote: View {
    var symbol: String
    var title: String
    var message: String
    var body: some View { VStack(spacing: 12) { Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(Palette.sage).padding(.bottom, 5); Text(title).font(.headline); Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4) }.frame(maxWidth: .infinity).padding(.vertical, 34).padding(.horizontal, 20) }
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 16).foregroundStyle(.white).background(Palette.sage.opacity(configuration.isPressed ? 0.82 : 1), in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14))).shadow(color: Palette.sage.opacity(configuration.isPressed ? 0.08 : 0.24), radius: configuration.isPressed ? 2 : 8, x: 0, y: configuration.isPressed ? 1 : 5).scaleEffect(configuration.isPressed ? 0.98 : 1).animation(.easeOut(duration: 0.16), value: configuration.isPressed) }
}

struct LiftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.shadow(color: Palette.sage.opacity(configuration.isPressed ? 0.02 : 0.12), radius: configuration.isPressed ? 2 : 8, x: 0, y: configuration.isPressed ? 1 : 5).scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.16), value: configuration.isPressed) }
}
