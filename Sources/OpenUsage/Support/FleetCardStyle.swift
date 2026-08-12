import SwiftUI

/// The shared card scaffold for the Fleet screen's Machines, Projects, and Live Sessions cards: a
/// caption-style section title with an optional trailing accessory over a grouped card of rows. It owns
/// the standard header paddings, the `cardSurface`, and the spring so the three cards stay identical.
struct FleetSection<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: density.headerPointSize, weight: .semibold))
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity)
            .cardSurface()
        }
    }
}

extension FleetSection {
    /// Positional-title form with an explicit trailing accessory.
    init(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, trailing: trailing, content: content)
    }
}

extension FleetSection where Trailing == EmptyView {
    /// Accessory-free form (no trailing view).
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

/// The three in-card status rows shared by the Fleet cards, so each empty/notice/loading line looks the
/// same regardless of which card renders it.
enum FleetCardRow {
    /// A centered, muted message filling the card (no snapshot, empty period, and the like).
    static func emptyState(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
    }

    /// A leading-aligned caption line, tinted secondary by default or with a passed tint (e.g. notice).
    static func notice(_ message: String, tint: AnyShapeStyle = AnyShapeStyle(.secondary)) -> some View {
        Text(message)
            .font(.caption2)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
    }

    /// A centered spinner with a message, for a first refresh with nothing to show yet.
    static func loading(_ message: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(message)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}
