import SwiftUI

/// Adding files: what goes where, one line on what needs the person, each file with its size, the one choice about
/// files already in the Marfa, then Cancel and the main button.
///
/// Put it inside the system's `sheet`. It is 520 wide, its words and buttons 20 in from the edge. Every row is the
/// same: the icon, the name, then the size; a file the Marfa holds already carries Already in Marfa after its name, and
/// a file that will be skipped is drawn in the secondary colour, and a file that could not be added carries why under
/// its name. More than six files scroll inside the group. While
/// files are dragged over it, an accent edge shows inside its own.
public struct AddFilesDialog<Rows: RandomAccessCollection>: View where Rows.Element: Identifiable {
    /// What a row shows.
    public struct RowFace {
        public var name: String
        public var size: Text?
        public var icon: String?
        public var family: TypeFamily
        /// Whether the Marfa holds the file already.
        public var isHeld: Bool
        /// Whether the file will not be added.
        public var isSkipped: Bool
        /// Why the file could not be added, shown under its name, or `nil` where it could.
        public var problem: Text?

        public init(
            name: String, size: Text?, icon: String?, family: TypeFamily, isHeld: Bool, isSkipped: Bool,
            problem: Text? = nil
        ) {
            self.name = name
            self.size = size
            self.icon = icon
            self.family = family
            self.isHeld = isHeld
            self.isSkipped = isSkipped
            self.problem = problem
        }
    }

    private let title: Text
    private let detail: Text?
    private let rows: Rows
    private let face: (Rows.Element) -> RowFace
    private let heldWords: Text
    private let skip: (words: Text, isOn: Binding<Bool>)?
    private let cancel: Text
    private let action: Text
    private let canAdd: Bool
    private let canCancel: Bool
    private let isTargeted: Bool
    private let onCancel: @MainActor () -> Void
    private let onAdd: @MainActor () -> Void

    /// Creates the dialog.
    ///
    /// - Parameters:
    ///   - title: What goes where, such as Add 3 Files to Lisbon, May 2027.
    ///   - detail: What needs the person, such as One is already in your Marfa, or `nil` when nothing does.
    ///   - rows: The files, in order.
    ///   - face: What a row shows.
    ///   - heldWords: Already in Marfa.
    ///   - skip: The choice about files already in the Marfa, or `nil` while it means nothing, such as offline.
    ///   - cancel: Cancel.
    ///   - action: The main button's words, such as Add 2 Files.
    ///   - canAdd: Whether the main button is available.
    ///   - canCancel: Whether Cancel is available: not while files are being added.
    ///   - isTargeted: Whether files are dragged over the dialog.
    public init(
        title: Text, detail: Text?, rows: Rows, face: @escaping (Rows.Element) -> RowFace, heldWords: Text,
        skip: (words: Text, isOn: Binding<Bool>)?, cancel: Text, action: Text, canAdd: Bool, canCancel: Bool,
        isTargeted: Bool, onCancel: @escaping @MainActor () -> Void, onAdd: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.rows = rows
        self.face = face
        self.heldWords = heldWords
        self.skip = skip
        self.cancel = cancel
        self.action = action
        self.canAdd = canAdd
        self.canCancel = canCancel
        self.isTargeted = isTargeted
        self.onCancel = onCancel
        self.onAdd = onAdd
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            VStack(alignment: .leading, spacing: Spacing.step6) {
                title.textStyle(.title3)
                if let detail {
                    detail
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            files
            if let skip {
                Toggle(isOn: skip.isOn) { skip.words }
                    .toggleStyle(.checkbox)
            }
            HStack(spacing: Spacing.step8) {
                Spacer(minLength: 0)
                CommandButton(action: onCancel) { cancel }
                    .keyboardShortcut(.cancelAction)
                    .disabled(!canCancel)
                CommandButton(.main, action: onAdd) { action }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(Spacing.dialogInset)
        .scaledFrame(width: PartSize.addFilesDialog)
        .background(DesignColor.raised)
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: PartSize.addFilesDropEdge)
                    .padding(Spacing.hairline)
                    .allowsHitTesting(false)
            }
        }
    }

    private var files: some View {
        let list = SurfaceGroup {
            ForEach(rows) { row in self.row(face(row)) }
        }
        return Group {
            if rows.count > PartSize.addFilesRows {
                ScrollView { list }
                    .scaledFrame(height: RowHeight.list * CGFloat(PartSize.addFilesRows))
                    .clipShape(.rect(cornerRadius: Radius.surface))
            } else {
                list
            }
        }
    }

    private func row(_ face: RowFace) -> some View {
        HStack(spacing: Spacing.related) {
            TypeIcon(face.icon, family: face.family)
                .opacity(face.isSkipped ? ControlFade.iconButton : 1)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                HStack(spacing: Spacing.step6) {
                    Text(verbatim: face.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if face.isHeld {
                        TagLabel(heldWords).fixedSize()
                    }
                }
                if let problem = face.problem {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.step6) {
                        Image(symbol: .warning).textStyle(.callout).foregroundStyle(DesignColor.destructive)
                            .accessibilityHidden(true)
                        problem
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let size = face.size {
                size
                    .textStyle(.callout)
                    .monospacedDigit()
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
        .foregroundStyle(face.isSkipped ? DesignColor.textSecondary : DesignColor.text)
        .padding(.horizontal, Spacing.textEdge)
        .padding(.vertical, face.problem == nil ? 0 : Spacing.step6)
        .scaledFrame(minHeight: RowHeight.list)
    }
}

#if DEBUG
struct AddFilesDialogGallery: View {
    private struct File: Identifiable {
        var id: String { name }
        var name: String
        var size: String
        var held = false
        var problem: String?
    }

    @State private var skip = true

    var body: some View {
        VStack(spacing: Spacing.step24) {
            dialog(
                [
                    File(name: "azulejos.jpg", size: "3.4 MB", held: true),
                    File(name: "ferry-times.pdf", size: "212 KB"),
                    File(name: "miradouro.heic", size: "2.9 MB"),
                ], detail: Text(verbatim: "One is already in your Marfa."), isTargeted: false)
            dialog(
                (1...9).map { File(name: "IMG_04\($0).heic", size: "\($0).1 MB") },
                detail: Text(verbatim: "Copies can’t be checked now, so every file will be added."), isTargeted: true)
            dialog(
                [
                    File(
                        name: "ferry-times.pdf", size: "212 KB", problem: "The Marfa can’t be reached right now."),
                    File(name: "Ferry timetables", size: "", problem: "Only files can be added."),
                ],
                detail: Text(verbatim: "Added 1 file. 2 files couldn’t be added. Choose Add to try again."),
                isTargeted: false)
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }

    private func dialog(_ files: [File], detail: Text?, isTargeted: Bool) -> some View {
        AddFilesDialog(
            title: Text(verbatim: "Add \(files.count) Files to Lisbon, May 2027"), detail: detail, rows: files,
            face: { file in
                .init(
                    name: file.name, size: Text(verbatim: file.size), icon: "lucide:file-image", family: .sky,
                    isHeld: file.held, isSkipped: file.held && skip,
                    problem: file.problem.map { Text(verbatim: $0) })
            }, heldWords: Text(verbatim: "Already in Marfa"),
            skip: (Text(verbatim: "Skip files already in your Marfa"), $skip), cancel: Text(Words.cancel),
            action: Text(Words.addFiles(count: files.filter { !($0.held && skip) }.count)), canAdd: true,
            canCancel: true, isTargeted: isTargeted, onCancel: nothing, onAdd: nothing)
    }
}

#Preview("Light") {
    AddFilesDialogGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    AddFilesDialogGallery().preferredColorScheme(.dark)
}
#endif
