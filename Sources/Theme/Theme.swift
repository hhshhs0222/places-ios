import SwiftUI

extension Color {
    static let pAccent = Color(red: 47/255, green: 111/255, blue: 237/255)
    static let pAccent2 = Color(red: 122/255, green: 168/255, blue: 255/255)
    static let pBg = Color(red: 244/255, green: 246/255, blue: 251/255)
    static let pCard = Color.white
    static let pText = Color(red: 31/255, green: 39/255, blue: 51/255)
    static let pMuted = Color(red: 138/255, green: 148/255, blue: 166/255)
    static let pBorder = Color(red: 233/255, green: 237/255, blue: 245/255)
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pCard)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.pBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .padding(.vertical, 11).padding(.horizontal, 20)
            .background(Color.pAccent.opacity(configuration.isPressed ? 0.8 : 1))
            .cornerRadius(11)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(.pAccent)
            .padding(.vertical, 9).padding(.horizontal, 16)
            .background(Color.pAccent.opacity(configuration.isPressed ? 0.12 : 0.06))
            .cornerRadius(10)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 17, weight: .bold)).foregroundColor(.pText)
    }
}