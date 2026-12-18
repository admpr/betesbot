import SwiftUI

/// The first visit has one way to import and the same + used for every later entry.
struct PrivateDiaryWelcome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    let compact: Bool

    var body: some View {
        VStack(spacing: compact ? 17 : 24) {
            if !type.isAccessibilitySize {
                illustration
            }
            VStack(spacing: 10) {
                Text("Start your diary")
                    .font(.rounded(.title, .bold)).tracking(-0.7)
                Text("Use + to log an entry or bring in your history.")
                    .font(.body).foregroundStyle(Paint.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Use the Add entry button or import your history.")
            }
            Button {
                model.open(.sources)
            } label: {
                Label("Import records", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(ActionStyle(secondary: true))
            .accessibilityIdentifier("firstImport")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, compact ? 14 : 22)
        .frame(maxWidth: 430)
        .frame(maxWidth: .infinity)
        .padding(.top, type.isAccessibilitySize ? 12 : compact ? 32 : 68)
    }

    private var illustration: some View {
        ZStack {
            Circle().fill(.radialGradient(colors: [Paint.sky, Paint.canvas.opacity(0)],
                                          center: .center, startRadius: 18, endRadius: 126))
                .frame(width: 254, height: 254)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Paint.blue.opacity(0.65), Paint.action],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 104, height: 133)
                .rotationEffect(.degrees(-11)).offset(x: -14, y: -3)
            VStack(alignment: .leading, spacing: 11) {
                Capsule().fill(Paint.blue.opacity(0.45)).frame(width: 29, height: 8)
                ForEach([68, 51, 61], id: \.self) { width in
                    Capsule().fill(Paint.line).frame(width: CGFloat(width), height: 5)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 23).padding(.leading, 17)
            .frame(width: 103, height: 127, alignment: .topLeading)
            .background(Paint.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Paint.shadow.opacity(0.1), radius: 11, y: 7)
            .rotationEffect(.degrees(7)).offset(x: 4)
            BotMark(size: 74, animated: true).offset(x: 51, y: 37)
            Glint().fill(Paint.blue.opacity(0.5)).frame(width: 12, height: 15).offset(x: -94, y: 5)
            Glint().fill(Paint.blue.opacity(0.75)).frame(width: 17, height: 20).offset(x: 77, y: -60)
        }
        .frame(height: 182)
        .accessibilityHidden(true)
    }
}
