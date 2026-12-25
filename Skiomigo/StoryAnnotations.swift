import SwiftUI
import UIKit

/// Annotations posées sur toute la vidéo, façon story : textes et dessin à la main.
/// Les positions et tailles sont relatives au cadre, pour un rendu identique à l'écran et à l'export.
struct StoryAnnotations {
    struct Note: Identifiable {
        let id = UUID()
        var text: String
        var position = CGPoint(x: 0.5, y: 0.35)
        /// Taille des lettres, en fraction de la largeur.
        var size = 0.08
        var color = UIColor.white
        var boxed = false
    }

    struct Stroke {
        var points: [CGPoint]
        var color: UIColor
    }

    var notes: [Note] = []
    var strokes: [Stroke] = []

    static let colors: [UIColor] = [.white, .black, .systemYellow, .systemRed, .systemPink, .systemPurple, .systemTeal, .systemGreen]

    var isEmpty: Bool { notes.isEmpty && strokes.isEmpty }

    /// Dessine dans le contexte UIKit courant.
    func draw(in size: CGSize) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(size.width * 0.012)
        for stroke in strokes where !stroke.points.isEmpty {
            let points = stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            context.setStrokeColor(stroke.color.cgColor)
            context.move(to: points[0])
            for point in points { context.addLine(to: point) }
            context.strokePath()
        }
        for note in notes {
            let frame = Self.frame(of: note, in: size)
            if note.boxed {
                (note.color == .black ? UIColor.white : UIColor.black.withAlphaComponent(0.7)).setFill()
                UIBezierPath(roundedRect: frame.insetBy(dx: -size.width * 0.025, dy: -size.width * 0.012),
                             cornerRadius: size.width * 0.025).fill()
            }
            (note.text as NSString).draw(in: frame, withAttributes: Self.attributes(of: note, in: size))
        }
    }

    /// Image transparente à la taille de la vidéo.
    func image(size: CGSize) -> UIImage? {
        guard !isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(in: size) }
    }

    static func frame(of note: Note, in size: CGSize) -> CGRect {
        let bounds = (note.text as NSString).boundingRect(
            with: CGSize(width: size.width * 0.9, height: size.height),
            options: .usesLineFragmentOrigin, attributes: attributes(of: note, in: size), context: nil)
        return CGRect(x: note.position.x * size.width - ceil(bounds.width) / 2,
                      y: note.position.y * size.height - ceil(bounds.height) / 2,
                      width: ceil(bounds.width), height: ceil(bounds.height))
    }

    private static func attributes(of note: Note, in size: CGSize) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(note.boxed || note.color == .black ? 0 : 0.7)
        shadow.shadowBlurRadius = size.width * 0.012
        return [.font: UIFont.systemFont(ofSize: size.width * note.size, weight: .heavy),
                .foregroundColor: note.color, .paragraphStyle: paragraph, .shadow: shadow]
    }
}

/// Éditeur : on ajoute du texte qu'on déplace au doigt, ou on dessine.
struct AnnotationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var annotations: StoryAnnotations
    /// La première photo ou vidéo, pour placer les annotations.
    let first: DayPhoto?

    @State private var background: UIImage?

    @State private var drawing = false
    @State private var color = UIColor.white
    @State private var selected: UUID?
    @State private var dragStart: CGPoint?
    @State private var drawingStroke = false
    @FocusState private var typing: Bool

    private var index: Int? { annotations.notes.firstIndex { $0.id == selected } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        Color.black
                        if let background { Image(uiImage: background).resizable().scaledToFill().frame(width: size.width, height: size.height) }
                        Canvas { context, size in
                            context.withCGContext { cg in
                                UIGraphicsPushContext(cg)
                                annotations.draw(in: size)
                                UIGraphicsPopContext()
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 14))
                    .contentShape(.rect)
                    .gesture(gesture(size))
                }
                .aspectRatio(9 / 16, contentMode: .fit)

                if let index, !drawing {
                    HStack {
                        TextField("Votre texte", text: $annotations.notes[index].text)
                            .textFieldStyle(.roundedBorder)
                            .focused($typing)
                        Button("Fond", systemImage: annotations.notes[index].boxed ? "a.square.fill" : "a.square") {
                            annotations.notes[index].boxed.toggle()
                        }
                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                            annotations.notes.remove(at: index)
                            selected = nil
                        }
                    }
                    .labelStyle(.iconOnly)
                    Slider(value: $annotations.notes[index].size, in: 0.04...0.18) { Text("Taille") }
                }

                HStack {
                    ForEach(StoryAnnotations.colors, id: \.self) { choice in
                        Button {
                            color = choice
                            if let index, !drawing { annotations.notes[index].color = choice }
                        } label: {
                            Circle().fill(Color(choice)).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(color == choice ? Color.accentColor : Color.gray.opacity(0.5),
                                                         lineWidth: color == choice ? 3 : 1))
                        }
                        .accessibilityLabel(choice.accessibilityName)
                    }
                }

                HStack {
                    Button("Texte", systemImage: "textformat") {
                        drawing = false
                        let note = StoryAnnotations.Note(text: String(localized: "Votre texte"), color: color)
                        annotations.notes.append(note)
                        selected = note.id
                        typing = true
                    }
                    .buttonStyle(.bordered)
                    Toggle(isOn: $drawing) { Label("Dessiner", systemImage: "pencil.tip") }
                        .toggleStyle(.button)
                    Button("Effacer le trait", systemImage: "arrow.uturn.backward") {
                        _ = annotations.strokes.popLast()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(annotations.strokes.isEmpty)
                }
            }
            .padding()
            .task {
                guard let first else { return }
                for await image in PhotoLibrary.image(first.asset, size: CGSize(width: 1080, height: 1920)) { background = image }
            }
            .onChange(of: drawing) { if drawing { typing = false } }
            .navigationTitle("Annotations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("OK") { dismiss() } }
        }
    }

    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let point = CGPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                if drawing {
                    if drawingStroke {
                        annotations.strokes[annotations.strokes.count - 1].points.append(point)
                    } else {
                        annotations.strokes.append(.init(points: [point], color: color))
                        drawingStroke = true
                    }
                    return
                }
                if dragStart == nil {
                    // Le texte touché devient celui qu'on déplace.
                    let hit = annotations.notes.last {
                        StoryAnnotations.frame(of: $0, in: size).insetBy(dx: -20, dy: -20).contains(value.startLocation)
                    }
                    selected = hit?.id
                    if hit == nil { typing = false }
                    dragStart = hit?.position ?? .zero
                }
                if let index, let dragStart {
                    annotations.notes[index].position = CGPoint(x: dragStart.x + value.translation.width / size.width,
                                                                y: dragStart.y + value.translation.height / size.height)
                }
            }
            .onEnded { _ in (dragStart, drawingStroke) = (nil, false) }
    }
}
