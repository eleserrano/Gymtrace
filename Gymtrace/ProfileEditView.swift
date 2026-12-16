import SwiftUI
import SwiftData
import PhotosUI
import UIKit

/// Crear o editar el perfil: foto, nombre, peso y altura.
struct ProfileEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let profile: UserProfile?

    @State private var name = ""
    @State private var weightText = ""
    @State private var heightText = ""
    @State private var photo: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var loaded = false
    @AppStorage("weeklyGoal") private var weeklyGoal = 4

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var initials: String {
        trimmedName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        ProfileAvatar(photo: photo, initials: initials, size: 96)

                        HStack(spacing: 20) {
                            PhotosPicker(selection: $pickerItem, matching: .images) {
                                Text(photo == nil ? "Añadir foto" : "Cambiar foto")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.borderless)

                            if photo != nil {
                                Button("Quitar", role: .destructive) { photo = nil }
                                    .font(.subheadline)
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section("Datos") {
                    TextField("Nombre", text: $name)
                        .textContentType(.name)

                    LabeledContent("Peso corporal") {
                        HStack(spacing: 4) {
                            TextField("—", text: $weightText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text("kg").foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Altura") {
                        HStack(spacing: 4) {
                            TextField("—", text: $heightText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text("cm").foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Objetivo semanal") {
                    Stepper("\(weeklyGoal) días a la semana", value: $weeklyGoal, in: 1...7)
                }
            }
            .navigationTitle(profile == nil ? "Crear perfil" : "Editar perfil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(trimmedName.isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { dismissKeyboard() }
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        photo = Self.downscaled(data)
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        if let profile {
            name = profile.name
            weightText = NumberField.string(from: profile.bodyWeight)
            heightText = NumberField.string(from: profile.height)
            photo = profile.photo
        }
        loaded = true
    }

    private func save() {
        let target: UserProfile
        if let profile {
            target = profile
        } else {
            target = UserProfile()
            context.insert(target)
        }
        target.name = trimmedName
        target.bodyWeight = NumberField.number(from: weightText)
        target.height = NumberField.number(from: heightText)
        target.photo = photo
        try? context.save()
        dismiss()
    }

    /// Reduce la foto para que no ocupe mucho.
    static func downscaled(_ data: Data, maxSide: CGFloat = 600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
