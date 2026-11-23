import SwiftUI

/// An illustrated stand-in for the camera; no device or image asset is required.
struct DemoPortraitView: View {
    var body: some View {
        Canvas { context, size in
            let side = max(size.width, size.height)
            var scene = context
            scene.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            scene.scaleBy(x: side / 300, y: side / 300)
            Self.drawStudio(in: scene)
            Self.drawPortrait(in: scene)
        }
        .clipped()
        .accessibilityLabel("Anteprima illustrata della webcam")
        .accessibilityAddTraits(.isImage)
    }

    private static let skin = Color(red: 0.87, green: 0.64, blue: 0.48)
    private static let skinLight = Color(red: 0.97, green: 0.77, blue: 0.60)
    private static let hair = Color(red: 0.20, green: 0.18, blue: 0.15)
    private static let ink = Color(red: 0.18, green: 0.23, blue: 0.21)

    private static func drawStudio(in context: GraphicsContext) {
        context.fill(Path(CGRect(x: 0, y: 0, width: 300, height: 300)), with: .linearGradient(
            Gradient(colors: [Color(red: 0.87, green: 0.90, blue: 0.82),
                              Color(red: 0.64, green: 0.71, blue: 0.62)]),
            startPoint: CGPoint(x: 30, y: 10), endPoint: CGPoint(x: 280, y: 300)))
        context.fill(Path(roundedRect: CGRect(x: 23, y: 31, width: 75, height: 170), cornerRadius: 11),
                     with: .color(.white.opacity(0.16)))
        context.fill(Path(ellipseIn: CGRect(x: 214, y: 53, width: 130, height: 204)),
                     with: .color(Color(red: 0.81, green: 0.86, blue: 0.75).opacity(0.38)))
        var light = Path()
        light.move(to: CGPoint(x: 32, y: 118))
        light.addLine(to: CGPoint(x: 89, y: 118))
        context.stroke(light, with: .color(.white.opacity(0.18)), lineWidth: 2)
    }

    private static func drawPortrait(in context: GraphicsContext) {
        var shoulders = Path()
        shoulders.move(to: CGPoint(x: 27, y: 310))
        shoulders.addCurve(to: CGPoint(x: 88, y: 231), control1: CGPoint(x: 36, y: 262), control2: CGPoint(x: 55, y: 239))
        shoulders.addCurve(to: CGPoint(x: 207, y: 231), control1: CGPoint(x: 128, y: 216), control2: CGPoint(x: 173, y: 216))
        shoulders.addCurve(to: CGPoint(x: 277, y: 310), control1: CGPoint(x: 245, y: 244), control2: CGPoint(x: 268, y: 272))
        shoulders.closeSubpath()
        context.fill(shoulders, with: .linearGradient(Gradient(colors: [ink, Color(red: 0.25, green: 0.31, blue: 0.28)]),
                                                     startPoint: CGPoint(x: 230, y: 240), endPoint: CGPoint(x: 70, y: 310)))

        var neck = Path()
        neck.move(to: CGPoint(x: 127, y: 178))
        neck.addLine(to: CGPoint(x: 173, y: 178))
        neck.addLine(to: CGPoint(x: 180, y: 226))
        neck.addQuadCurve(to: CGPoint(x: 120, y: 226), control: CGPoint(x: 150, y: 254))
        neck.closeSubpath()
        context.fill(neck, with: .linearGradient(Gradient(colors: [skin, skinLight]),
                                               startPoint: CGPoint(x: 150, y: 188), endPoint: CGPoint(x: 143, y: 237)))

        var backHair = Path()
        backHair.move(to: CGPoint(x: 95, y: 140))
        backHair.addCurve(to: CGPoint(x: 102, y: 67), control1: CGPoint(x: 82, y: 116), control2: CGPoint(x: 82, y: 82))
        backHair.addCurve(to: CGPoint(x: 180, y: 51), control1: CGPoint(x: 119, y: 40), control2: CGPoint(x: 159, y: 40))
        backHair.addCurve(to: CGPoint(x: 204, y: 143), control1: CGPoint(x: 215, y: 65), control2: CGPoint(x: 217, y: 112))
        backHair.closeSubpath()
        context.fill(backHair, with: .color(hair))
        for ear in [CGRect(x: 94, y: 123, width: 21, height: 34), CGRect(x: 187, y: 123, width: 21, height: 34)] {
            context.fill(Path(ellipseIn: ear), with: .color(skin))
        }

        var face = Path()
        face.move(to: CGPoint(x: 106, y: 109))
        face.addCurve(to: CGPoint(x: 151, y: 73), control1: CGPoint(x: 106, y: 83), control2: CGPoint(x: 128, y: 70))
        face.addCurve(to: CGPoint(x: 196, y: 110), control1: CGPoint(x: 177, y: 72), control2: CGPoint(x: 194, y: 87))
        face.addCurve(to: CGPoint(x: 185, y: 170), control1: CGPoint(x: 198, y: 135), control2: CGPoint(x: 196, y: 154))
        face.addCurve(to: CGPoint(x: 151, y: 196), control1: CGPoint(x: 175, y: 188), control2: CGPoint(x: 162, y: 196))
        face.addCurve(to: CGPoint(x: 114, y: 168), control1: CGPoint(x: 136, y: 196), control2: CGPoint(x: 121, y: 184))
        face.addCurve(to: CGPoint(x: 106, y: 109), control1: CGPoint(x: 105, y: 151), control2: CGPoint(x: 104, y: 132))
        context.fill(face, with: .linearGradient(Gradient(colors: [skinLight, skin]),
                                               startPoint: CGPoint(x: 110, y: 110), endPoint: CGPoint(x: 204, y: 169)))
        context.fill(Path(ellipseIn: CGRect(x: 111, y: 147, width: 24, height: 13)),
                     with: .color(Color(red: 0.83, green: 0.43, blue: 0.36).opacity(0.14)))
        context.fill(Path(ellipseIn: CGRect(x: 169, y: 147, width: 22, height: 12)),
                     with: .color(Color(red: 0.83, green: 0.43, blue: 0.36).opacity(0.12)))

        var fringe = Path()
        fringe.move(to: CGPoint(x: 101, y: 128))
        fringe.addCurve(to: CGPoint(x: 107, y: 84), control1: CGPoint(x: 94, y: 115), control2: CGPoint(x: 97, y: 96))
        fringe.addCurve(to: CGPoint(x: 190, y: 76), control1: CGPoint(x: 128, y: 54), control2: CGPoint(x: 173, y: 60))
        fringe.addCurve(to: CGPoint(x: 199, y: 132), control1: CGPoint(x: 205, y: 91), control2: CGPoint(x: 204, y: 111))
        fringe.addLine(to: CGPoint(x: 189, y: 111))
        fringe.addQuadCurve(to: CGPoint(x: 171, y: 87), control: CGPoint(x: 188, y: 94))
        fringe.addCurve(to: CGPoint(x: 113, y: 105), control1: CGPoint(x: 155, y: 101), control2: CGPoint(x: 135, y: 109))
        fringe.closeSubpath()
        context.fill(fringe, with: .color(hair))
        var hairLight = Path()
        hairLight.move(to: CGPoint(x: 116, y: 83))
        hairLight.addCurve(to: CGPoint(x: 177, y: 73), control1: CGPoint(x: 133, y: 66), control2: CGPoint(x: 156, y: 65))
        context.stroke(hairLight, with: .color(Color(red: 0.49, green: 0.42, blue: 0.32).opacity(0.35)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

        var features = Path()
        features.move(to: CGPoint(x: 118, y: 121))
        features.addQuadCurve(to: CGPoint(x: 136, y: 120), control: CGPoint(x: 127, y: 117))
        features.move(to: CGPoint(x: 163, y: 120))
        features.addQuadCurve(to: CGPoint(x: 181, y: 122), control: CGPoint(x: 172, y: 117))
        context.stroke(features, with: .color(hair.opacity(0.85)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        for eye in [CGRect(x: 125, y: 132, width: 5, height: 6), CGRect(x: 169, y: 132, width: 5, height: 6)] {
            context.fill(Path(ellipseIn: eye), with: .color(hair))
        }
        var nose = Path()
        nose.move(to: CGPoint(x: 150, y: 136))
        nose.addQuadCurve(to: CGPoint(x: 146, y: 153), control: CGPoint(x: 148, y: 145))
        nose.addQuadCurve(to: CGPoint(x: 154, y: 154), control: CGPoint(x: 150, y: 156))
        context.stroke(nose, with: .color(Color(red: 0.64, green: 0.38, blue: 0.27).opacity(0.48)),
                       style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        var smile = Path()
        smile.move(to: CGPoint(x: 137, y: 169))
        smile.addQuadCurve(to: CGPoint(x: 164, y: 168), control: CGPoint(x: 152, y: 179))
        context.stroke(smile, with: .color(Color(red: 0.49, green: 0.29, blue: 0.23)),
                       style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        var collar = Path()
        collar.move(to: CGPoint(x: 112, y: 229))
        collar.addQuadCurve(to: CGPoint(x: 188, y: 229), control: CGPoint(x: 150, y: 267))
        context.stroke(collar, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
}
