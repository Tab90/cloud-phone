import SwiftUI

struct FileItem: Identifiable {
    let url: URL
    let isDirectory: Bool
    let size: Int64

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var pathExtension: String { url.pathExtension.lowercased() }

    static let binaryExtensions: Set<String> = [
        "mca", "mcr", "dat", "dat_old", "jar", "zip", "gz", "nbt", "png", "ico", "bin", "class", "so", "dylib", "lock"
    ]

    var isTextEditable: Bool {
        !isDirectory && !FileItem.binaryExtensions.contains(pathExtension) && size <= 2_000_000
    }
}

struct FileBrowserView: View {
    let directory: URL

    @State private var items: [FileItem] = []
    @State private var errorMessage: String?
    @State private var showNewFile = false
    @State private var showNewFolder = false
    @State private var showRename = false
    @State private var showDeleteConfirm = false
    @State private var newName = ""
    @State private var renameText = ""
    @State private var renameItem: FileItem?
    @State private var deleteItem: FileItem?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Theme.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if items.isEmpty {
                        Text("This folder is empty.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 40)
                    }
                    ForEach(items) { item in
                        NavigationLink {
                            if item.isDirectory {
                                FileBrowserView(directory: item.url)
                            } else {
                                FileViewer(url: item.url)
                            }
                        } label: {
                            FileRow(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                renameItem = item
                                renameText = item.name
                                showRename = true
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deleteItem = item
                                showDeleteConfirm = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .navigationTitle(directory.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        newName = ""
                        showNewFile = true
                    } label: {
                        Label("New File", systemImage: "doc.badge.plus")
                    }
                    Button {
                        newName = ""
                        showNewFolder = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .onAppear { load() }
        .alert("New File", isPresented: $showNewFile) {
            TextField("filename.txt", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Create") { create(isDirectory: false) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New Folder", isPresented: $showNewFolder) {
            TextField("folder name", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Create") { create(isDirectory: true) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename", isPresented: $showRename) {
            TextField("Name", text: $renameText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Rename") { rename() }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Delete \(deleteItem?.name ?? "item")?",
            isPresented: $showDeleteConfirm
        ) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func load() {
        let fm = FileManager.default
        do {
            let urls = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: []
            )
            var loaded: [FileItem] = []
            for url in urls {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                loaded.append(
                    FileItem(
                        url: url,
                        isDirectory: values?.isDirectory ?? false,
                        size: Int64(values?.fileSize ?? 0)
                    )
                )
            }
            loaded.sort { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
            items = loaded
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return nil }
        return name
    }

    private func create(isDirectory: Bool) {
        guard let name = validName(newName) else {
            errorMessage = "Enter a name without slashes."
            return
        }
        let url = directory.appendingPathComponent(name)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path) else {
            errorMessage = "\(name) already exists."
            return
        }
        do {
            if isDirectory {
                try fm.createDirectory(at: url, withIntermediateDirectories: false)
            } else if !fm.createFile(atPath: url.path, contents: Data()) {
                errorMessage = "Could not create \(name)."
                return
            }
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func rename() {
        guard let item = renameItem, let name = validName(renameText), name != item.name else { return }
        let destination = item.url.deletingLastPathComponent().appendingPathComponent(name)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else {
            errorMessage = "\(name) already exists."
            return
        }
        do {
            try fm.moveItem(at: item.url, to: destination)
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() {
        guard let item = deleteItem else { return }
        do {
            try FileManager.default.removeItem(at: item.url)
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct FileRow: View {
    let item: FileItem

    private var icon: String {
        if item.isDirectory { return "folder.fill" }
        if item.isTextEditable { return "doc.text.fill" }
        return "doc.fill"
    }

    private var subtitle: String {
        if item.isDirectory { return "Folder" }
        if item.size >= 1_048_576 { return String(format: "%.1f MB", Double(item.size) / 1_048_576) }
        if item.size >= 1024 { return String(format: "%.1f KB", Double(item.size) / 1024) }
        return "\(item.size) bytes"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(item.isDirectory ? Theme.accent : Theme.textSecondary)
                .frame(width: 30, height: 30)
                .background(
                    (item.isDirectory ? Theme.accent : Color.white).opacity(0.1),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary.opacity(0.6))
        }
        .padding(10)
        .cardBackground(cornerRadius: 12)
    }
}

struct FileViewer: View {
    let url: URL

    @State private var isBinary = false
    @State private var size: Int64 = 0
    @State private var ready = false

    var body: some View {
        Group {
            if !ready {
                ZStack {
                    Theme.background.ignoresSafeArea()
                    ProgressView().tint(Theme.accent)
                }
            } else if isBinary {
                BinaryFileView(url: url, size: size)
            } else {
                FileEditorView(url: url)
            }
        }
        .onAppear {
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            isBinary = FileItem.binaryExtensions.contains(url.pathExtension.lowercased()) || size > 2_000_000
            ready = true
        }
    }
}

struct BinaryFileView: View {
    let url: URL
    let size: Int64

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "doc.zipper")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(Theme.accent)
                Text(url.lastPathComponent)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(size >= 1_048_576 ? String(format: "%.1f MB", Double(size) / 1_048_576) : String(format: "%.1f KB", Double(size) / 1024))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Label("Protected binary file", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.orange.opacity(0.14), in: Capsule())
                Text("World region data, jars and other binary files are kept read-only in the editor.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct FileEditorView: View {
    let url: URL

    @State private var text = ""
    @State private var original = ""
    @State private var loaded = false
    @State private var errorMessage: String?
    @State private var savedFlash = false

    private var isDirty: Bool { loaded && text != original }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if loaded {
                TextEditor(text: $text)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(10)
                    .background(Theme.console, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(12)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Theme.red)
                    .padding(20)
            } else {
                ProgressView().tint(Theme.accent)
            }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") { save() }
                    .font(.subheadline.weight(.semibold))
                    .disabled(!isDirty)
            }
        }
        .overlay(alignment: .top) {
            if savedFlash {
                Text("Saved")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.green.opacity(0.9), in: Capsule())
                    .padding(.top, 8)
            }
        }
        .onAppear { load() }
        .onDisappear {
            if isDirty { save(showFlash: false) }
        }
    }

    private func load() {
        guard !loaded, errorMessage == nil else { return }
        do {
            let data = try Data(contentsOf: url)
            guard let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                errorMessage = "This file is not text and cannot be edited here."
                return
            }
            text = string
            original = string
            loaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save(showFlash: Bool = true) {
        guard loaded else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            original = text
            guard showFlash else { return }
            savedFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                savedFlash = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
