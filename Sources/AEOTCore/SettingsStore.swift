import Foundation
import Observation

public enum ThemeChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// The window's base colour in the dark theme (the light theme stays white).
public enum BackgroundStyle: String, CaseIterable, Identifiable {
    case gray, black, custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gray: "AEOT Gray"
        case .black: "Black (like Warp)"
        case .custom: "Custom"
        }
    }
}

/// How the background blur is tinted.
public enum BlurStyle: String, CaseIterable, Identifiable {
    case light, dark

    public var id: String { rawValue }
    public var title: String { self == .light ? "Light" : "Dark" }
}

/// Appearance preferences, persisted in UserDefaults.
@Observable
public final class SettingsStore {
    public static let maxTransparency = 0.7

    enum Key {
        static let theme = "theme"
        static let transparency = "windowTransparency"
        static let blur = "backgroundBlur"
        static let background = "backgroundStyle"
        static let customBackground = "customBackgroundColor"
        static let blurStyle = "blurStyle"
    }

    public static let grayHex: UInt32 = 0x1C1C1E
    public static let blackHex: UInt32 = 0x0B0B0C
    public static let lightHex: UInt32 = 0xFFFFFF

    @ObservationIgnored private let defaults: UserDefaults
    private var storedTheme: ThemeChoice
    private var storedTransparency: Double
    private var storedBlur: Bool
    private var storedBackground: BackgroundStyle
    private var storedCustomBackground: UInt32
    private var storedBlurStyle: BlurStyle

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        storedTheme = defaults.string(forKey: Key.theme).flatMap(ThemeChoice.init(rawValue:)) ?? .system
        storedTransparency = Self.clamp(defaults.double(forKey: Key.transparency))
        storedBlur = defaults.object(forKey: Key.blur) as? Bool ?? true
        storedBackground = defaults.string(forKey: Key.background).flatMap(BackgroundStyle.init(rawValue:)) ?? .gray
        storedCustomBackground = (defaults.object(forKey: Key.customBackground) as? Int).map { UInt32(truncatingIfNeeded: $0) & 0xFFFFFF }
            ?? Self.blackHex
        storedBlurStyle = defaults.string(forKey: Key.blurStyle).flatMap(BlurStyle.init(rawValue:)) ?? .light
    }

    public var background: BackgroundStyle {
        get { storedBackground }
        set {
            storedBackground = newValue
            defaults.set(newValue.rawValue, forKey: Key.background)
        }
    }

    /// 0xRRGGBB used by `.custom`.
    public var customBackgroundHex: UInt32 {
        get { storedCustomBackground }
        set {
            storedCustomBackground = newValue & 0xFFFFFF
            defaults.set(Int(storedCustomBackground), forKey: Key.customBackground)
        }
    }

    public var blurStyle: BlurStyle {
        get { storedBlurStyle }
        set {
            storedBlurStyle = newValue
            defaults.set(newValue.rawValue, forKey: Key.blurStyle)
        }
    }

    /// The window's base colour (0xRRGGBB) for the current theme.
    public func backgroundHex(isDark: Bool) -> UInt32 {
        guard isDark else { return Self.lightHex }
        switch background {
        case .gray: return Self.grayHex
        case .black: return Self.blackHex
        case .custom: return customBackgroundHex
        }
    }

    public var theme: ThemeChoice {
        get { storedTheme }
        set {
            storedTheme = newValue
            defaults.set(newValue.rawValue, forKey: Key.theme)
        }
    }

    /// 0 (opaque) … `maxTransparency`.
    public var transparency: Double {
        get { storedTransparency }
        set {
            storedTransparency = Self.clamp(newValue)
            defaults.set(storedTransparency, forKey: Key.transparency)
        }
    }

    public var blurEnabled: Bool {
        get { storedBlur }
        set {
            storedBlur = newValue
            defaults.set(newValue, forKey: Key.blur)
        }
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), maxTransparency)
    }
}
