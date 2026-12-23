import SwiftUI
import PulseKit

/// Shows the documents in /docs/legal, which are bundled with the app. The web
/// app publishes the same files, so there is one copy to keep up to date.
enum LegalDocument: String, Identifiable {
    case terms = "terms-of-service"
    case privacy = "privacy-policy"
    var id: String { rawValue }
    var title: String { self == .terms ? "Terms of Service" : "Privacy Policy" }

    var text: String {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "md"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return "This document couldn't be loaded." }
        func config(_ key: String, _ fallback: String) -> String {
            let v = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            return v.isEmpty ? fallback : v
        }
        return raw
            .replacingOccurrences(of: "{{APP}}", with: PulseKitConfig.appName)
            .replacingOccurrences(of: "{{OPERATOR}}", with: config("PBLegalName", "the developer of \(PulseKitConfig.appName)"))
            .replacingOccurrences(of: "{{CONTACT}}", with: config("PBSupportEmail", "the support contact on our App Store or TestFlight page"))
            .replacingOccurrences(of: "{{LAW}}", with: config("PBGoverningLaw", "the place where the developer lives"))
    }
}

struct LegalView: View {
    let document: LegalDocument
    @State private var blocks: [Block] = []

    private struct Block: Identifiable {
        enum Kind { case title, heading, bullet, paragraph }
        let id: Int
        let kind: Kind
        let text: AttributedString
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(blocks) { b in
                    switch b.kind {
                    case .title: Text(b.text).font(Midnight.display(28)).accessibilityAddTraits(.isHeader)
                    case .heading: Text(b.text).font(.headline).padding(.top, 12).accessibilityAddTraits(.isHeader)
                    case .bullet:
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("•").accessibilityHidden(true)
                            Text(b.text)
                        }
                        .font(.subheadline)
                    case .paragraph: Text(b.text).font(.subheadline)
                    }
                }
            }
            .foregroundStyle(Midnight.text)
            .textSelection(.enabled)
            .padding(20)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Midnight.background)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if blocks.isEmpty { blocks = Self.parse(document.text) } }
    }

    /// The documents use only "#", "##", "- " and one-line paragraphs.
    private static func parse(_ text: String) -> [Block] {
        text.components(separatedBy: "\n").filter { !$0.isEmpty }.enumerated().map { i, line in
            let (kind, body): (Block.Kind, String) =
                line.hasPrefix("## ") ? (.heading, String(line.dropFirst(3)))
                : line.hasPrefix("# ") ? (.title, String(line.dropFirst(2)))
                : line.hasPrefix("- ") ? (.bullet, String(line.dropFirst(2)))
                : (.paragraph, line)
            return Block(id: i, kind: kind, text: (try? AttributedString(markdown: body)) ?? AttributedString(body))
        }
    }
}
