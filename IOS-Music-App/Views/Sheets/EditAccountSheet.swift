import SwiftUI
import PhotosUI

struct EditAccountSheet: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(ProfileKeys.name) private var name = "Your Name"
    @AppStorage(ProfileKeys.handle) private var handle = "you"

    @State private var pickerItem: PhotosPickerItem?
    @State private var photo: UIImage? = ProfilePhoto.load()

    var body: some View {
        NavigationStack {
            Form {
                Section("Photo") {
                    HStack(spacing: Theme.Spacing.m) {
                        preview

                        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                            PhotosPicker(
                                selection: $pickerItem,
                                matching: .images
                            ) {
                                Label("Choose Photo", systemImage: "photo")
                            }

                            if photo != nil {
                                Button("Remove Photo", role: .destructive) {
                                    ProfilePhoto.remove()
                                    photo = nil
                                }
                            }
                        }
                    }
                }
                .glassRows()

                Section("Name") {
                    TextField("Your name", text: $name)
                        .textInputAutocapitalization(.words)
                }
                .glassRows()

                Section("Username") {
                    TextField("username", text: $handle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .glassRows()
            }
            .glassListBackground()
            .navigationTitle("Edit Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }

                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        ProfilePhoto.save(data)
                        photo = ProfilePhoto.load()
                    }
                }
            }
        }
        .glassSheet()
    }

    @ViewBuilder
    private var preview: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: 72, height: 72)
                .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Photo storage

enum ProfilePhoto {
    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "profile.jpg")
    }

    static func load() -> UIImage? {
        UIImage(contentsOfFile: fileURL.path)
    }

    static func save(_ data: Data) {
        guard let image = UIImage(data: data) else { return }

        let resized = image.scaled(maxDimension: 1600)

        try? resized
            .jpegData(compressionQuality: 0.85)?
            .write(to: fileURL, options: .atomic)
    }

    static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

private extension UIImage {
    func scaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }

        let scale = maxDimension / longest
        let newSize = CGSize(
            width: size.width * scale,
            height: size.height * scale
        )

        return UIGraphicsImageRenderer(size: newSize).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
