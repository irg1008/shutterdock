/// Looks like photos on film, made for this app. The names are its own, since those of real films belong to their makers.
public enum FilmLook: String, CaseIterable, Sendable {
    case harbor = "Harbor", postcard = "Postcard", matinee = "Matinee", attic = "Attic", daybreak = "Daybreak"
    case nightBus = "Night Bus", newsprint = "Newsprint", silver = "Silver"

    public var cube: Cube { Cube(color) }

    var color: ColorEdit {
        var color = ColorEdit()
        switch self {
        // Soft and a little warm, like a negative.
        case .harbor:
            (color.warmth, color.contrast, color.highlights, color.shadows, color.saturation) = (0.12, -0.05, -0.3, 0.2, -0.12)
            color.curves.all = Curve((0, 0.035), (0.25, 0.24), (0.75, 0.78), (1, 0.97))
            color.curves.red = Curve((0, 0), (0.25, 0.235), (0.75, 0.765), (1, 1))
            color.curves.blue = Curve((0, 0.03), (0.3, 0.31), (0.8, 0.77), (1, 0.95))
        // Strong and clean, like a slide.
        case .postcard:
            (color.contrast, color.saturation, color.vibrance, color.warmth, color.blacks) = (0.35, 0.18, 0.2, 0.08, -0.35)
            color.curves.blue = Curve((0, 0), (0.25, 0.265), (0.75, 0.74), (1, 0.98))
        // Teal shadows and golden lights, like at the cinema.
        case .matinee:
            (color.contrast, color.saturation, color.highlights) = (0.15, -0.1, -0.2)
            color.curves.red = Curve((0, 0), (0.25, 0.2), (0.75, 0.79), (1, 1))
            color.curves.green = Curve((0, 0.01), (0.25, 0.255), (0.75, 0.75), (1, 0.98))
            color.curves.blue = Curve((0, 0.045), (0.25, 0.305), (0.75, 0.69), (1, 0.9))
        // A faded print from a box.
        case .attic:
            (color.contrast, color.saturation, color.warmth) = (-0.1, -0.25, 0.2)
            color.curves.all = Curve((0, 0.09), (0.25, 0.28), (0.75, 0.76), (1, 0.93))
            color.curves.red = Curve((0, 0.02), (0.5, 0.53), (1, 1))
            color.curves.blue = Curve((0, 0.02), (0.5, 0.47), (1, 0.9))
        // Bright and pale.
        case .daybreak:
            (color.exposure, color.contrast, color.shadows, color.highlights, color.saturation, color.tint) = (0.12, -0.2, 0.35, -0.25, -0.18, 0.08)
            color.curves.all = Curve((0, 0.05), (0.5, 0.54), (1, 0.98))
            color.curves.blue = Curve((0, 0.03), (0.5, 0.515), (1, 0.97))
        // Blue nights with warm lamps.
        case .nightBus:
            (color.warmth, color.tint, color.contrast, color.shadows, color.saturation) = (-0.3, -0.08, 0.2, 0.1, -0.05)
            color.curves.red = Curve((0, 0), (0.3, 0.27), (0.8, 0.83), (1, 1))
            color.curves.blue = Curve((0, 0.05), (0.4, 0.43), (0.85, 0.8), (1, 0.93))
        // Hard black and white.
        case .newsprint:
            (color.saturation, color.contrast, color.shadows, color.whites) = (-1, 0.55, -0.1, 0.3)
            color.curves.all = Curve((0, 0.03), (0.5, 0.5), (1, 1))
        // Soft black and white, a little warm.
        case .silver:
            (color.saturation, color.contrast, color.shadows, color.highlights) = (-1, 0.1, 0.2, -0.2)
            color.curves.all = Curve((0, 0.04), (0.5, 0.51), (1, 0.98))
            color.curves.red = Curve((0, 0.012), (0.5, 0.515), (1, 1))
            color.curves.blue = Curve((0, 0), (0.5, 0.485), (1, 0.965))
        }
        return color
    }
}
