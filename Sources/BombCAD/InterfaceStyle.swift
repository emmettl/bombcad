import SwiftUI

/// A problem shown in place, in a sheet or a section: red, behind a warning sign, wrapped rather
/// than cut, and selectable so that a path or a reason can be copied. One look for every such line,
/// where each panel had its own (some plain red text, some with a sign, some cut to one line).
struct ErrorNote: View {
    let text: String
    var font: Font = .callout

    init(_ text: String, font: Font = .callout) {
        self.text = text
        self.font = font
    }

    var body: some View {
        Label {
            Text(text).textSelection(.enabled)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(font)
        .foregroundStyle(.red)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What went wrong with a file, for its alert: the title says what failed, the message why, where
/// the alert was once titled "File error" with both in its message.
struct FileProblem: Equatable {
    var title: String
    var message: String

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    init(_ title: String, _ error: Error) {
        self.init(title: title, message: error.localizedDescription)
    }
}

extension View {
    /// The card drawn over the 3D view: the time, the legends, the import's progress and hints. One
    /// material and one corner, where they had four corners between them.
    func viewportCard(padding: CGFloat = 10) -> some View {
        self.padding(padding).background(.regularMaterial, in: .rect(cornerRadius: 10))
    }
}
