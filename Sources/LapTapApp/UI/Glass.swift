import SwiftUI

/// Liquid Glass on macOS 26 and later; the closest material look on macOS 14–15.
///
/// Offscreen snapshots (`--snapshot`) can't capture glass or materials — the window server draws them — so
/// there a flat translucent stand-in is used. Each availability check sits alone in its own modifier:
/// `else if #available` chains in view builders crash at runtime on the current SDK.
extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 18, tint: Color? = nil, interactive: Bool = false) -> some View {
        if Snapshotter.isRequested {
            self.background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.white.opacity(0.72))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill((tint ?? .clear).opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.9)))
                    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
            }
        } else {
            self.modifier(GlassCard(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
        }
    }

    @ViewBuilder
    func glassChip(tint: Color? = nil) -> some View {
        if Snapshotter.isRequested {
            self.background(Capsule().fill(Color.white.opacity(0.35)).overlay(Capsule().fill((tint ?? .clear).opacity(0.6)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.7))))
        } else {
            self.modifier(GlassChip(tint: tint))
        }
    }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if Snapshotter.isRequested {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        } else {
            self.modifier(GlassButton(prominent: prominent))
        }
    }

    /// Groups nearby glass shapes so they blend like system controls (no-op before macOS 26).
    func glassGroup(spacing: CGFloat = 12) -> some View {
        modifier(GlassGroup(spacing: spacing))
    }
}

private struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat, tint: Color?, interactive: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: .rect(cornerRadius: cornerRadius))
        } else {
            content.background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(.regularMaterial)
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill((tint ?? .clear).opacity(0.5)))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.18)))
            }
        }
    }
}

private struct GlassChip: ViewModifier {
    let tint: Color?
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(Glass.regular.tint(tint), in: .capsule)
        } else {
            content.background(Capsule().fill(.ultraThinMaterial).overlay(Capsule().fill((tint ?? .clear).opacity(0.5))))
        }
    }
}

private struct GlassButton: ViewModifier {
    let prominent: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }
}

private struct GlassGroup: ViewModifier {
    let spacing: CGFloat
    func body(content: Content) -> some View {
        if #available(macOS 26, *), !Snapshotter.isRequested {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Window backdrop: the user's wallpaper, heavily blurred and softened, so glass has something to refract
/// and the app feels like part of their desktop. Falls back to a quiet gradient.
struct AppBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    private var art: MacArtwork { MacArtwork.shared }

    var body: some View {
        ZStack {
            if let wp = art.wallpaper {
                Color.clear.overlay {
                    Image(decorative: wp, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .blur(radius: 70, opaque: true)
                        .saturation(1.1)
                }
                .clipped()
            } else {
                LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.86), Color(red: 0.55, green: 0.38, blue: 0.82)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            Rectangle().fill(scheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.55))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
