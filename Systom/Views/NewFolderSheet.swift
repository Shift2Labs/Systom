import SwiftUI

struct NewFolderSheet: View {
    @ObservedObject var navigation: NavigationState
    @ObservedObject var store: DirectoryStore
    @Binding var isPresented: Bool

    @State private var name: String = ""
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Folder")
                .font(.headline)

            Text("Create a folder in:")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(navigation.currentURL.path)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.middle)

            TextField("Folder name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(create)

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Button("Create") {
                    create()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            name = FileOps.uniqueUntitledFolderName(in: navigation.currentURL)
            errorText = nil
        }
    }

    private func create() {
        do {
            let created = try FileOps.createFolder(named: name, in: navigation.currentURL)
            store.refresh(navigation.currentURL)
            navigation.selectedURLs = [created]
            isPresented = false
        } catch {
            errorText = error.localizedDescription
        }
    }
}
