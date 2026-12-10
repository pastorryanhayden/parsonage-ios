import PhotosUI
import SwiftUI
import UIKit

struct JournalEntry: Decodable, Identifiable, Sendable {
    let id: Int
    let entryDate: String
    let body: String?
    let author: Author
    let canEdit: Bool
    let photos: [Photo]

    struct Author: Decodable, Sendable {
        let name: String?
        let color: String?
    }

    struct Photo: Decodable, Identifiable, Sendable, Hashable {
        let id: Int
        let width: Int
        let height: Int
        /// Signed links that work without the sign-in token for a few hours.
        let url: URL
        let thumbUrl: URL
    }
}

struct JournalFeed: Decodable, Sendable {
    let entries: [JournalEntry]
    let nextBefore: Int?
}

/// The family journal: everyone's entries, newest first.
struct JournalView: View {
    let family: FamilyClient
    @Binding var composing: Bool
    @State private var entries: [JournalEntry] = []
    @State private var nextBefore: Int?
    @State private var loaded = false
    @State private var loadingMore = false
    @State private var error: String?
    @State private var editing: JournalEntry?
    @State private var viewing: PhotoSelection?

    var body: some View {
        Group {
            if let error, entries.isEmpty {
                ContentUnavailableView {
                    Label("Couldn’t load the journal", systemImage: "wifi.exclamationmark")
                } description: { Text(error) } actions: {
                    Button("Try again") { Task { await reload() } }
                }
            } else if !loaded {
                Color.clear
            } else if entries.isEmpty {
                ContentUnavailableView {
                    Label("Nothing here yet", systemImage: "book")
                } description: {
                    Text("Write about today, or add a few photos.")
                } actions: {
                    Button("New entry") { composing = true }
                }
            } else {
                List {
                    ForEach(entries) { entry in
                        EntryRow(entry: entry) { photo in
                            viewing = PhotoSelection(photos: entry.photos, current: photo)
                        }
                        .swipeActions {
                            if entry.canEdit {
                                Button("Delete", role: .destructive) { Task { await delete(entry) } }
                                Button("Edit") { editing = entry }
                            }
                        }
                        .contextMenu {
                            if entry.canEdit {
                                Button("Edit", systemImage: "pencil") { editing = entry }
                                Button("Delete", systemImage: "trash", role: .destructive) { Task { await delete(entry) } }
                            }
                        }
                        .onAppear {
                            if entry.id == entries.last?.id { Task { await loadMore() } }
                        }
                    }
                    if loadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
                .listStyle(.plain)
                .refreshable { await reload() }
            }
        }
        .navigationTitle("Journal")
        .fullScreenLoading(!loaded && (error == nil || !entries.isEmpty))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { composing = true } label: { Label("New entry", systemImage: "square.and.pencil") }
            }
        }
        .task { if !loaded { await reload() } }
        .sheet(isPresented: $composing) {
            JournalComposer(family: family, entry: nil) { Task { await reload() } }
        }
        .sheet(item: $editing) { entry in
            JournalComposer(family: family, entry: entry) { Task { await reload() } }
        }
        .fullScreenCover(item: $viewing) { selection in
            PhotoViewer(selection: selection)
        }
    }

    private func reload() async {
        do {
            let feed: JournalFeed = try await family.get("journal")
            entries = feed.entries
            nextBefore = feed.nextBefore
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
        loaded = true
    }

    private func loadMore() async {
        guard let before = nextBefore, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let feed: JournalFeed = try await family.get("journal", query: [URLQueryItem(name: "before", value: String(before))])
            entries += feed.entries.filter { new in !entries.contains { $0.id == new.id } }
            nextBefore = feed.nextBefore
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ entry: JournalEntry) async {
        do {
            try await family.save("journal/\(entry.id)", "DELETE")
            entries.removeAll { $0.id == entry.id }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct EntryRow: View {
    let entry: JournalEntry
    let open: (JournalEntry.Photo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(Color(eventHex: entry.author.color ?? "") ?? .parsonageGreen).frame(width: 10, height: 10)
                Text(entry.author.name ?? "Someone").font(.subheadline.weight(.semibold))
                Text(CalendarDates.date(entry.entryDate).map { CalendarDates.label($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? entry.entryDate)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let body = entry.body {
                Text(body)
            }
            if !entry.photos.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(entry.photos) { photo in
                        Button { open(photo) } label: {
                            Color.secondary.opacity(0.15)
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    AsyncImage(url: photo.thumbUrl) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        ProgressView()
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo")
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct PhotoSelection: Identifiable {
    let photos: [JournalEntry.Photo]
    var current: JournalEntry.Photo
    var id: Int { current.id }
}

private struct PhotoViewer: View {
    @State var selection: PhotoSelection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TabView(selection: $selection.current) {
                ForEach(selection.photos) { photo in
                    AsyncImage(url: photo.url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView().tint(.white)
                    }
                    .tag(photo)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: selection.photos.count > 1 ? .always : .never))
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }
}

/// Writes a new entry (words and photos), or edits an entry's words and date.
struct JournalComposer: View {
    let family: FamilyClient
    let entry: JournalEntry?
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var date: Date
    @State private var picked: [PhotosPickerItem] = []
    @State private var photos: [PickedPhoto] = []
    @State private var preparing = 0
    @State private var showingCamera = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var writing: Bool

    static let maxPhotos = 20

    init(family: FamilyClient, entry: JournalEntry?, saved: @escaping () -> Void) {
        self.family = family
        self.entry = entry
        self.saved = saved
        _text = State(initialValue: entry?.body ?? "")
        // The date picker works in this phone's time zone, so read the day there too.
        _date = State(initialValue: entry.flatMap {
            try? Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash).parse($0.entryDate)
        } ?? Date())
    }

    private var canSave: Bool {
        !busy && preparing == 0 && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !photos.isEmpty || !(entry?.photos.isEmpty ?? true))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened today?", text: $text, axis: .vertical)
                        .lineLimit(5...)
                        .focused($writing)
                }
                if entry == nil {
                    Section {
                        if !photos.isEmpty || preparing > 0 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(photos) { photo in
                                        Image(uiImage: photo.thumbnail)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 76, height: 76)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                            .overlay(alignment: .topTrailing) {
                                                Button {
                                                    photos.removeAll { $0.id == photo.id }
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .symbolRenderingMode(.palette)
                                                        .foregroundStyle(.white, .black.opacity(0.6))
                                                }
                                                .padding(3)
                                                .accessibilityLabel("Remove photo")
                                            }
                                    }
                                    if preparing > 0 {
                                        ProgressView().frame(width: 76, height: 76)
                                    }
                                }
                            }
                        }
                        PhotosPicker(selection: $picked, maxSelectionCount: max(1, Self.maxPhotos - photos.count), matching: .images) {
                            Label("Add photos", systemImage: "photo.on.rectangle")
                        }
                        .disabled(photos.count >= Self.maxPhotos)
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { showingCamera = true } label: { Label("Take a photo", systemImage: "camera") }
                                .disabled(photos.count >= Self.maxPhotos)
                        }
                    }
                } else if let entry, !entry.photos.isEmpty {
                    Section {
                        Text(entry.photos.count == 1 ? "1 photo" : "\(entry.photos.count) photos")
                            .foregroundStyle(.secondary)
                    } footer: {
                        Text("Add or remove photos on the Parsonage website.")
                    }
                }
                Section {
                    DatePicker("Date", selection: $date, in: ...Date().addingTimeInterval(86_400 * 366), displayedComponents: .date)
                }
            }
            .navigationTitle(entry == nil ? "New Entry" : "Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }.disabled(!canSave)
                    }
                }
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task { await add(items) }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker { image in
                    Task { await add(image: image) }
                }
                .ignoresSafeArea()
            }
            .alert("Couldn’t save the entry", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
            .onAppear { if entry == nil { writing = true } }
        }
        .interactiveDismissDisabled(busy || !photos.isEmpty || !text.isEmpty)
    }

    private func add(_ items: [PhotosPickerItem]) async {
        preparing += items.count
        for item in items {
            defer { preparing -= 1 }
            guard photos.count < Self.maxPhotos,
                  let data = try? await item.loadTransferable(type: Data.self),
                  let photo = await PickedPhoto.make(from: data) else { continue }
            photos.append(photo)
        }
    }

    private func add(image: UIImage) async {
        preparing += 1
        defer { preparing -= 1 }
        if photos.count < Self.maxPhotos, let photo = await PickedPhoto.make(from: image) {
            photos.append(photo)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let day = CalendarDates.key(date, in: .current)
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let entry {
                try await family.save("journal/\(entry.id)", "PATCH", ["body": words, "entry_date": day])
            } else {
                var fields = ["entry_date": day]
                if !words.isEmpty { fields["body"] = words }
                let _: JournalEntry = try await family.session.upload(
                    "journal", household: family.household, fields: fields,
                    files: photos.map { (field: "photos[]", data: $0.jpeg) }
                )
            }
            saved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A photo ready to upload: turned upright, no bigger than 2048 pixels on its
/// long side, saved as JPEG (which also leaves out where it was taken).
struct PickedPhoto: Identifiable, Sendable {
    let id = UUID()
    let jpeg: Data
    let thumbnail: UIImage

    static func make(from data: Data) async -> PickedPhoto? {
        guard let image = UIImage(data: data) else { return nil }
        return await make(from: image)
    }

    static func make(from image: UIImage) async -> PickedPhoto? {
        await Task.detached(priority: .userInitiated) {
            guard let jpeg = resized(image, longEdge: 2048).jpegData(compressionQuality: 0.85) else { return nil }
            return PickedPhoto(jpeg: jpeg, thumbnail: resized(image, longEdge: 240))
        }.value
    }

    private static func resized(_ image: UIImage, longEdge: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, longEdge / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// The camera, for a photo taken right now.
struct CameraPicker: UIViewControllerRepresentable {
    let taken: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.taken(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
