import SwiftUI
import SwiftData
import UIKit
import Photos
import UniformTypeIdentifiers

// ============================================================
// Resumen del entreno en imagen PNG (para compartir o guardar)
// ============================================================

/// Datos ya preparados para dibujar la tarjeta (sin depender de la base de datos)
struct WorkoutSummaryData {
    struct ExerciseLine: Identifiable {
        let id: Int
        let name: String
        let sets: [String]
    }

    let title: String
    let date: String
    let shortDate: String
    let gym: String
    let duration: String
    let volume: String
    let setCount: Int
    let exercises: [ExerciseLine]
    let userName: String?
    let accent: Color

    init(workout: Workout, userName: String?, accent: Color) {
        title = workout.displayName
        date = Fmt.dateTime(workout.startedAt)
        shortDate = Fmt.shortDate(workout.startedAt)
        gym = workout.gym?.name ?? "Sin gimnasio"
        duration = Fmt.duration(workout.duration)
        volume = "\(Fmt.weight(workout.volume)) kg"
        setCount = workout.completedSets.count
        exercises = workout.sortedEntries.enumerated().compactMap { index, entry in
            let done = entry.sortedSets.filter(\.done)
            guard !done.isEmpty else { return nil }
            return ExerciseLine(id: index,
                                name: entry.exercise?.name ?? "Ejercicio eliminado",
                                sets: done.map { "\(Fmt.weight($0.weight)) kg × \($0.reps)" })
        }
        self.userName = userName
        self.accent = accent
    }
}

/// La tarjeta que se convierte en imagen
struct WorkoutSummaryCard: View {
    let data: WorkoutSummaryData

    private let soft = Color(red: 0.965, green: 0.965, blue: 0.975)
    private let grey = Color(red: 0.45, green: 0.45, blue: 0.48)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Cabecera
            VStack(alignment: .leading, spacing: 6) {
                Text("ENTRENO COMPLETADO")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.85))
                Text(data.title)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(data.date)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                Label(data.gym, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [data.accent, data.accent.opacity(0.78)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )

            // Cifras
            HStack(spacing: 0) {
                stat("Duración", data.duration)
                Rectangle().fill(grey.opacity(0.25)).frame(width: 1, height: 34)
                stat("Volumen", data.volume)
                Rectangle().fill(grey.opacity(0.25)).frame(width: 1, height: 34)
                stat("Series", "\(data.setCount)")
            }
            .padding(.vertical, 14)
            .background(soft)

            // Ejercicios y series
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(data.exercises.enumerated()), id: \.element.id) { position, exercise in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(exercise.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(data.accent)
                            Spacer(minLength: 8)
                            Text(exercise.sets.count == 1 ? "1 serie" : "\(exercise.sets.count) series")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(grey)
                        }
                        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, line in
                            HStack(spacing: 10) {
                                Text("\(index + 1)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(grey)
                                    .frame(width: 16, alignment: .leading)
                                Text(line)
                                    .font(.system(size: 14).monospacedDigit())
                                    .foregroundStyle(.black)
                            }
                        }
                    }
                    .padding(.vertical, 12)
                    if position < data.exercises.count - 1 {
                        Rectangle().fill(grey.opacity(0.18)).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 8)

            // Pie: nombre de la app y del usuario
            HStack(spacing: 8) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(data.accent)
                Text("GymTrace")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(.black)
                Spacer()
                if let name = data.userName {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(grey)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(soft)
        }
        .frame(width: 360)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .bold).monospacedDigit())
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(grey)
        }
        .frame(maxWidth: .infinity)
    }
}

// ============================================================
// Versión resumida con fondo transparente (tipo "sticker")
// ============================================================

enum ShareStyle: String, CaseIterable, Identifiable {
    case resumida = "Resumida"
    case completa = "Completa"
    var id: Self { self }
}

enum StickerTint: String, CaseIterable, Identifiable {
    case blanco = "Blanco"
    case negro = "Negro"
    case color = "Color"
    var id: Self { self }
}

struct WorkoutStickerCard: View {
    let data: WorkoutSummaryData
    let tint: StickerTint

    private var textColor: Color {
        switch tint {
        case .blanco: return .white
        case .negro: return .black
        case .color: return data.accent
        }
    }

    private var exerciseLines: [String] {
        let lines = data.exercises.map { "\($0.sets.count) × \($0.name)" }
        guard lines.count > 6 else { return lines }
        return Array(lines.prefix(5)) + ["+\(lines.count - 5) ejercicios más"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(data.title)
                    .font(.system(size: 34, weight: .heavy))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(data.shortDate) · \(data.gym)")
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(0.85)
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(exerciseLines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(data.accent)
                Text("GymTrace")
                    .font(.system(size: 17, weight: .heavy))
                if let name = data.userName {
                    Text("· \(name)")
                        .font(.system(size: 15, weight: .semibold))
                        .opacity(0.85)
                }
            }
            .padding(.top, 2)
        }
        .foregroundStyle(textColor)
        // Sombra suave para que el texto blanco se lea sobre cualquier foto
        .shadow(color: tint == .blanco ? .black.opacity(0.35) : .clear, radius: 3, y: 1)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .environment(\.colorScheme, .light)
    }
}

// ============================================================
// Hoja con la vista previa y los botones Compartir / Guardar / Copiar
// ============================================================

struct WorkoutShareView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [UserProfile]
    @AppStorage("accent") private var accent: AccentChoice = .rosa
    @AppStorage("shareStyle") private var style: ShareStyle = .resumida
    @AppStorage("stickerTint") private var tint: StickerTint = .blanco
    let workout: Workout
    var title = "¡Entreno completado!"

    @State private var image: UIImage?
    @State private var pngData: Data?
    @State private var fileURL: URL?
    @State private var message: String?

    private var showingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Estilo", selection: $style) {
                        ForEach(ShareStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if style == .resumida {
                        Picker("Texto", selection: $tint) {
                            ForEach(StickerTint.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                    }

                    preview

                    if style == .resumida {
                        Text("Solo las letras, sin fondo (el gris es de muestra). Pulsa «Copiar» y pégala en tu historia de Instagram encima de tu foto: podrás moverla y cambiarle el tamaño.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { buttons }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .alert(message ?? "", isPresented: showingMessage) {
                Button("OK") { }
            }
            .task(id: "\(style.rawValue)-\(tint.rawValue)-\(accent.rawValue)") { render() }
        }
    }

    // MARK: Vista previa

    @ViewBuilder
    private var preview: some View {
        if let image {
            if style == .resumida {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(tint == .negro
                                  ? AnyShapeStyle(Color(white: 0.9))
                                  : AnyShapeStyle(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.12)],
                                                                 startPoint: .top, endPoint: .bottom)))
                    )
            } else {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            }
        } else {
            ProgressView().padding(60)
        }
    }

    // MARK: Botones

    @ViewBuilder
    private var buttons: some View {
        if let image, let fileURL {
            HStack(spacing: 10) {
                if style == .resumida {
                    Button(action: copyImage) {
                        Label("Copiar", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }

                Button(action: saveToPhotos) {
                    Label("Guardar", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(SecondaryButtonStyle())

                if style == .resumida {
                    ShareLink(item: fileURL,
                              preview: SharePreview(workout.displayName, image: Image(uiImage: image))) {
                        Label("Enviar", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else {
                    ShareLink(item: fileURL,
                              preview: SharePreview(workout.displayName, image: Image(uiImage: image))) {
                        Label("Compartir", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .labelStyle(.titleAndIcon)
            .padding()
            .background(.bar)
        }
    }

    // MARK: Acciones

    @MainActor
    private func render() {
        let name = profiles.first?.name.trimmingCharacters(in: .whitespaces) ?? ""
        let data = WorkoutSummaryData(workout: workout, userName: name.isEmpty ? nil : name, accent: accent.color)

        let renderer: ImageRenderer<AnyView>
        if style == .resumida {
            renderer = ImageRenderer(content: AnyView(WorkoutStickerCard(data: data, tint: tint)))
            renderer.isOpaque = false // fondo transparente
        } else {
            renderer = ImageRenderer(content: AnyView(WorkoutSummaryCard(data: data)))
        }
        renderer.scale = 3 // 1080 px de ancho
        guard let rendered = renderer.uiImage, let png = rendered.pngData() else { return }
        image = rendered
        pngData = png

        let safeName = workout.displayName
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        let suffix = style == .resumida ? " (resumen)" : ""
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GymTrace - \(safeName)\(suffix).png")
        try? png.write(to: url, options: .atomic)
        fileURL = url
    }

    /// Guarda el PNG tal cual (conserva la transparencia)
    private func saveToPhotos() {
        guard let png = pngData else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in message = "Permite a GymTrace añadir fotos en Ajustes > Privacidad > Fotos." }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }) { ok, _ in
                Task { @MainActor in message = ok ? "Imagen guardada en Fotos" : "No se pudo guardar la imagen" }
            }
        }
    }

    /// Copia el PNG para pegarlo en Instagram, WhatsApp, Notas…
    private func copyImage() {
        guard let png = pngData else { return }
        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
        message = "¡Copiada! En tu historia de Instagram toca «Aa», mantén pulsado y elige «Pegar». Luego muévela y ajusta el tamaño con dos dedos."
    }
}
