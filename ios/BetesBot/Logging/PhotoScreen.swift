import AVFoundation
import PhotosUI
import SwiftUI
import Vision

struct PhotoScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var camera = false
    @State private var error: String?
    @State private var isStaged = true
    @State private var portions: Int?
    @State private var oats = true
    @State private var otherName = ""
    @State private var inspecting = false
    @State private var labels: [String] = []
    @State private var request: UUID?
    @State private var savedID: String?

    private var isStory: Bool {
        model.diary.entry(DemoDiary.photoID) == nil && model.isDemo
    }

    var body: some View {
        SheetBody {
            if model.isDemo {
                if let savedID, let entry = model.diary.entry(savedID) {
                    Text("Meal saved").font(.rounded(.title, .bold))
                    EntryRow(entry: entry).surface()
                    Button("Back to diary") { model.show(.diary) }.buttonStyle(ActionStyle())
                } else {
                    photo
                    if let error { Footnote(error, icon: "exclamationmark.triangle") }
                    if inspecting {
                        ProgressView("Checking the image on this iPhone…").padding(.vertical, 12)
                    } else if isStaged && !isStory {
                        Text("This sample is already in your diary.").font(.rounded(.title3, .bold))
                        Text("Choose another photo or restart the demo.").foregroundStyle(Paint.dim)
                        Button("Demo controls") { model.open(.demo) }.buttonStyle(ActionStyle())
                    } else {
                        proposal
                    }
                    Footnote("Demo photos only. BetesBot doesn’t keep a copy.", icon: "lock")
                }
            }
        }
        .sheetTitle("Meal from a photo")
        .sensoryFeedback(.selection, trigger: portions)
        .onChange(of: selectedPhoto) { _, selected in
            guard let selected else { return }
            Task {
                do {
                    if let data = try await selected.loadTransferable(type: Data.self),
                       let value = UIImage(data: data), selected == selectedPhoto {
                        use(value)
                    } else { error = "Choose a photo this iPhone can open." }
                } catch { self.error = "Unable to load this photo. Try a different one." }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            MealCamera { value in
                camera = false
                if let value { use(value) }
            }.ignoresSafeArea()
        }
    }

    private var photo: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Group {
                    if let image { Image(uiImage: image).resizable() }
                    else { Image("Oats").resizable() }
                }
                .scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped()
                .accessibilityLabel(isStaged ? "Two glass jars of oats and berries" : "Selected meal photo")
            }
            HStack(spacing: 8) {
                Text(isStaged ? "Sample photo" : "On this iPhone")
                    .font(.rounded(.caption, .bold)).foregroundStyle(.white)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.62), in: Capsule())
                Spacer(minLength: 0)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { openCamera() } label: { Self.photoControl("camera.fill") }
                        .buttonStyle(TouchStyle()).accessibilityLabel("Take a photo")
                }
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Self.photoControl("photo.on.rectangle")
                }
                .buttonStyle(TouchStyle()).accessibilityLabel("Choose photo")
            }.padding(13)
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    nonisolated private static func photoControl(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white).frame(width: 44, height: 44)
            .background(.black.opacity(0.62), in: Circle())
    }

    private var pairedControls: AnyLayout {
        type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    @ViewBuilder private var proposal: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(oats ? "How many jars did you eat?" : "What did you eat?")
                .font(.rounded(.title2, .bold)).tracking(-0.5)
            if !isStaged {
                Text(labels.isEmpty ? "Only pick a saved recipe if it matches." :
                     "This iPhone recognized \(labels.joined(separator: ", ")). Check the recipe below.")
                    .foregroundStyle(Paint.dim).font(.subheadline)
            }
            Menu {
                Picker("Recipe", selection: $oats) {
                    Text("Overnight oats").tag(true)
                    Text("Other food").tag(false)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: oats ? "bookmark.fill" : "fork.knife").font(.footnote)
                    Text(oats ? "Overnight oats" : "Other food").font(.rounded(.subheadline, .bold))
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                }
                .foregroundStyle(Paint.tint).frame(minHeight: 44).contentShape(.rect)
            }
            .padding(.vertical, -8)
            .accessibilityIdentifier("photoRecipe")
            .onChange(of: oats) { _, _ in portions = nil }
            if oats {
                pairedControls {
                    portion(1, name: "One jar")
                    portion(2, name: isStaged ? "Both jars" : "Two jars")
                }
            } else {
                TextField("Food name", text: $otherName)
                    .padding(15).background(Paint.paper, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityIdentifier("photoName")
                Text("Carbs will stay unconfirmed.")
                    .font(.footnote).foregroundStyle(Paint.dim)
            }
        }
        Button("Confirm one meal") { save() }.buttonStyle(ActionStyle())
            .disabled(oats ? portions == nil : otherName.trimmed.isEmpty)
            .accessibilityIdentifier("confirmPhoto")
        if !isStaged && isStory {
            Button("Use the sample instead") {
                request = nil
                image = nil
                selectedPhoto = nil
                labels = []
                portions = nil
                isStaged = true
                oats = true
            }.font(.rounded(.subheadline))
        }
    }

    private func portion(_ value: Int, name: String) -> some View {
        let active = portions == value
        return Button { portions = value } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    HStack(spacing: -3) {
                        ForEach(0..<value, id: \.self) { i in
                            OatJar().rotationEffect(.degrees(i == 0 ? -6 : 6))
                        }
                    }.padding(.bottom, 4)
                    Spacer(minLength: 3)
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Paint.tint : Paint.faint)
                }
                Text(name).font(.rounded(.headline, .bold))
                if let grams = DemoDiary.oats.carbs {
                    Text("\((Double(value) * grams).compact) g carbs")
                        .font(.rounded(.subheadline, .medium)).foregroundStyle(active ? Paint.tint : Paint.dim)
                }
            }
            .multilineTextAlignment(.leading).padding(15)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(active ? Paint.sky : Paint.paper, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(active ? Paint.blue : .clear, lineWidth: 1.5))
        }
        .buttonStyle(TouchStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("photoPortion.\(value)")
    }

    private func openCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { error = "Camera permission is off. Choose an image or use the staged photo." }
        }
    }

    private func use(_ value: UIImage) {
        let token = UUID()
        request = token
        image = value
        inspecting = true
        isStaged = false
        oats = false
        portions = nil
        error = nil
        labels = []
        Task {
            let thumbnail = await value.byPreparingThumbnail(ofSize: CGSize(width: 720, height: 720))
            guard token == request else { return }
            guard let source = thumbnail?.cgImage else {
                inspecting = false
                return
            }
            let candidates = await Task.detached(priority: .userInitiated) {
                let classifier = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: source)
                do {
                    try handler.perform([classifier])
                    return (classifier.results ?? []).filter { $0.confidence > 0.4 }.prefix(3).map {
                        $0.identifier.replacingOccurrences(of: "_", with: " ")
                    }
                } catch { return [String]() }
            }.value
            guard token == request else { return }
            labels = candidates
            inspecting = false
        }
    }

    private func save() {
        guard model.isDemo else { return }
        let isStory = self.isStory
        let date = isStory ? (model.diary.demoDay ?? .now).at(9, 30) : model.logTime
        let portion = Double(portions ?? 1)
        let meal = Meal(name: oats ? DemoDiary.oats.name : otherName.trimmed, period: isStory ? .breakfast : .suggested(at: date),
                        carbs: oats ? DemoDiary.oats.carbs.map { $0 * portion } : nil,
                        recipeID: oats ? DemoDiary.oats.id : nil, servings: portion, unit: oats ? "jar" : "serving",
                        timing: .recorded, hasDemoPhoto: isStaged)
        let entry = Entry(id: isStory ? DemoDiary.photoID : UUID().uuidString, source: .photo, time: date,
                          details: .meal(meal), note: isStaged && oats && portion == 1 ? "One jar. The other is for tomorrow." : "")
        guard model.change("You confirmed a meal from a photo.", { $0.entries.append(entry) }) else { return }
        savedID = entry.id
        model.day = date
        if let match = model.diary.possibleMatch(for: entry) { model.open(.match(entry.id, match.id)) }
        else { model.show(.diary); model.toast("Meal saved") }
    }
}

/// The system camera for one photo.
struct MealCamera: UIViewControllerRepresentable {
    let complete: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let complete: (UIImage?) -> Void
        init(complete: @escaping (UIImage?) -> Void) { self.complete = complete }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete(info[.originalImage] as? UIImage)
        }
    }
}
