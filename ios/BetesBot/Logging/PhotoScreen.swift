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
                    pairedControls {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { openCamera() } label: { Label("Camera", systemImage: "camera") }
                                .buttonStyle(ActionStyle(secondary: true))
                        }
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("Photos", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(ActionStyle(secondary: true))
                        .accessibilityLabel("Choose photo")
                    }
                    if let error { Footnote(error, icon: "exclamationmark.triangle") }
                    if inspecting {
                        ProgressView("Checking the image on this iPhone…").padding(.vertical, 12)
                    } else if isStaged && !isStory {
                        Text("This sample is already in your diary.").font(.rounded(.title3, .bold))
                        Text("Start the photo demo again or choose a different staged photo above.")
                            .foregroundStyle(Paint.dim)
                        Button("Demo controls") { model.open(.demo) }.buttonStyle(ActionStyle())
                    } else {
                        proposal
                    }
                    Footnote("Use only a staged photo. It stays on this iPhone and isn’t saved with the draft. Nutrition comes from the recipe you confirm.", icon: "lock")
                }
            }
        }
        .sheetTitle("Meal from a photo")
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
            Text(isStaged ? "Sample photo" : "On this iPhone")
                .font(.rounded(.caption, .bold)).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(.black.opacity(0.57), in: Capsule())
                .padding(14)
        }
        .frame(height: 212)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var pairedControls: AnyLayout {
        type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    @ViewBuilder private var proposal: some View {
        VStack(alignment: .leading, spacing: 11) {
            if isStaged {
                Text("Two jars, one breakfast?").font(.rounded(.title2, .bold)).tracking(-0.4)
                Text("This sample uses your saved overnight oats. How many jars did you eat?")
                    .font(.body).foregroundStyle(Paint.dim)
            } else {
                Text("Which meal is this?").font(.rounded(.title2, .bold))
                Text(labels.isEmpty ? "I couldn’t identify a saved recipe. Choose one only if it matches." :
                     "On-device labels: \(labels.joined(separator: ", ")). Only you can confirm the recipe.")
                    .foregroundStyle(Paint.dim).font(.subheadline)
            }
            Picker("Recipe", selection: $oats) {
                Text("Overnight oats").tag(true)
                Text("Other food").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: oats) { _, _ in portions = nil }
            if oats {
                pairedControls {
                    portion(1, name: "One jar", caption: isStaged ? "Save one for tomorrow" : "One portion")
                    portion(2, name: "Both jars", caption: "Two portions")
                }
                if let portions, let grams = DemoDiary.oats.carbs {
                    Text("One meal · \(portions) \(portions == 1 ? "jar" : "jars") · \((Double(portions) * grams).compact) g carbs")
                        .font(.rounded(.subheadline, .bold)).foregroundStyle(Paint.tint).padding(.top, 4)
                }
            } else {
                TextField("Food name", text: $otherName)
                    .padding(15).background(Paint.paper, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityIdentifier("photoName")
                Text("Carbs will stay unconfirmed. You can add them later.")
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

    private func portion(_ value: Int, name: String, caption: String) -> some View {
        let active = portions == value
        return Button { portions = value } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(name).font(.rounded(.headline, .bold))
                    Spacer(minLength: 3)
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Paint.tint : Paint.faint)
                }
                Text(caption).font(.footnote).foregroundStyle(Paint.dim).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13).frame(maxWidth: .infinity, minHeight: 95, alignment: .topLeading)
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

private struct MealCamera: UIViewControllerRepresentable {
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
