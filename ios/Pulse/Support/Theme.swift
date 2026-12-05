import SwiftUI

/// Shared colours and small reusable views. Purely visual.
enum Theme {
    static let brand = Color(red: 0.49, green: 0.30, blue: 0.85)
    static let brandDeep = Color(red: 0.24, green: 0.13, blue: 0.48)
    static let callBackground = Color(red: 0.07, green: 0.05, blue: 0.14)

    static var brandGradient: LinearGradient {
        LinearGradient(colors: [brand, brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Circle with the person's initial on the brand gradient.
struct Avatar: View {
    let name: String
    var size: CGFloat = 52

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.brandGradient, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Avatar with expanding rings while a call is live.
struct PulsingAvatar: View {
    let name: String
    let isActive: Bool
    @State private var animate = false

    var body: some View {
        ZStack {
            if isActive {
                ForEach(0..<2, id: \.self) { ring in
                    Circle()
                        .stroke(Color.white.opacity(0.3), lineWidth: 2)
                        .frame(width: 128, height: 128)
                        .scaleEffect(animate ? 1.7 : 1)
                        .opacity(animate ? 0 : 1)
                        .animation(
                            .easeOut(duration: 2.2)
                                .repeatForever(autoreverses: false)
                                .delay(Double(ring) * 1.1),
                            value: animate
                        )
                }
            }
            Avatar(name: name, size: 128)
                .shadow(color: Theme.brand.opacity(0.6), radius: 24)
        }
        .frame(width: 200, height: 200)
        .onAppear { animate = isActive }
        .onChange(of: isActive) { _, active in animate = active }
    }
}
