import Cocoa
import Combine
import SwiftUI
import ServiceManagement
import Metal

extension GlobalSettings {
    /// The render resolution and upscaling every quality preset sets: the displays' own pixels
    /// (Your Display), drawn natively. Upscaling stays off; Low saves through its other settings. A later choice of the user's stands until a preset is applied again.
    mutating func applyResolutionPreset(_ quality: GSQuality) {
        renderResolution = .yourDisplay
        upscaling = .off
    }
}

enum GSQuality: CaseIterable {
    case low, medium, high, ultra

    /// The frame rate the preset sets (`GlobalSettings.fps`): Ultra draws at the display's refresh.
    /// WE's own presets set 10, 15, 25 and 30 (`getQualityPreset`, `ui/dist/scripts/scripts.js`);
    /// these follow the Mac's faster displays.
    var fps: Double {
        switch self {
        case .low: return 15
        case .medium: return 30
        case .high: return 60
        case .ultra: return GlobalSettings.unlimitedFPS
        }
    }
}

/// A playback rule's action (Settings › Performance › Playback). With several displays, WE
/// offers "Pause per monitor" (`pause`) and "Pause all" (`pauseAll`) for the rules about other
/// applications' windows (`PlaybackRules`); with one display only "Pause".
enum GSPlayback: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case keepRunning, mute, pause, pauseAll, stop
}

/// WE's `msaa` setting (none, x2, x4, x8): the scene pass draws multisampled and resolves into
/// `_rt_FullFrameBuffer` (`wallpaper64.exe` 0x140181dcc, 0x140183550, 0x1400d3310).
enum GSAntiAliasingQuality: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case none, msaa_x2, msaa_x4, msaa_x8

    /// Samples per pixel.
    var sampleCount: Int {
        switch self {
        case .none: return 1
        case .msaa_x2: return 2
        case .msaa_x4: return 4
        case .msaa_x8: return 8
        }
    }
}

/// WE's `postprocessing` setting (docs/lighting-plan.md §2.6): "disabled" turns bloom off,
/// "ultra" lets a scene with `bloom` and `hdr` draw in HDR, "displayhdr" also outputs HDR.
enum GSPostProcessingQuality: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case disabled, enabled, ultra, displayhdr
}

/// WE's `shadows` and `volumetrics` settings: disabled, low, medium, high, ultra.
enum GSLightingQuality: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case disabled, low, medium, high, ultra

    /// WE's number for the setting, 0 (disabled) … 4 (ultra).
    var level: Int {
        switch self {
        case .disabled: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        case .ultra: return 4
        }
    }
}

extension GSQuality {
    /// The `shadows` value WE's quality preset sets (`getQualityPreset` in WE's
    /// `ui/dist/scripts/scripts.js`): the preset's own name.
    var shadows: GSLightingQuality {
        switch self {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        case .ultra: return .ultra
        }
    }

    /// The `volumetrics` value the same preset sets: also the preset's own name.
    var volumetrics: GSLightingQuality { shadows }
}

/// The most particles one scene may hold (`ParticleBudget`); a scene authored with more is thinned
/// to it, every system alike.
enum GSParticleBudget: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case low, medium, high, unlimited

    /// The budget in particles; nil for no limit.
    var limit: Int? {
        switch self {
        case .low: return 10_000
        case .medium: return 25_000
        case .high: return 50_000
        case .unlimited: return nil
        }
    }
}

/// WE's "Texture Resolution" (config `resolution`: `full`, `half`, `auto`; `TextureReduction`).
/// WE's settings offer these three, labelled High Quality, High Performance and Automatic
/// (`ui/dist/scripts/scripts.js`, `textureResolutionOptions`).
enum GSTextureResolutionQuality: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case highQuality, highPerformance, automatic

    /// The setting a WE `config.json` `resolution` value means, as `wallpaper64.exe` reads it
    /// (0x1401155f6…0x14011562f): `full` and `half` exactly; anything else, including `auto`, a
    /// hand-written `quarter` or no value, is automatic.
    init(weConfigValue value: String?) {
        switch value {
        case "full": self = .highQuality
        case "half": self = .highPerformance
        default: self = .automatic
        }
    }
}

/// What the scene target is sized for (`SceneRenderResolution`); Render Resolution alone decides
/// it. `yourDisplay` draws at the displays' backing pixels (1920×1080 on a 1× 1080p display,
/// 5120×2880 on a 5K iMac), whatever the wallpaper's size; `uhd4K` draws at 4K, the long side 3840
/// at the display's shape, and the composite fits that to the display; `full` draws at the
/// wallpaper's authored size and places that onto the display as WE does. Upscaling then draws a
/// share of whichever target (`GSUpscaling`, `GSRenderScale`).
enum GSRenderResolution: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case yourDisplay, uhd4K, full

    /// The long side `uhd4K` draws at.
    static let uhd4KLongSide: Float = 3840
}

/// "Upscaling": the scene drawn at `GSRenderScale` of its size, which the final composite scales
/// up bilinearly.
enum GSUpscaling: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case off, bilinear
}

/// "Render scale": the share of each side of the scene target drawn when upscaling.
enum GSRenderScale: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case percent50, percent67, percent75

    var factor: Float {
        switch self {
        case .percent50: return 0.5
        case .percent67: return 2.0 / 3
        case .percent75: return 0.75
        }
    }
}

/// "Effect Detail": the size a layer's effects run at (`SceneEffectDetail`). `full` runs them at
/// the layer's texture size, as WE does; `matchDisplay` at most at the layer's size on screen in
/// the scene target. The scene target's own size is Render Resolution's alone (`GSRenderResolution`).
enum GSSceneDetail: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case matchDisplay, full
}
struct GlobalSettings: Codable {
    static let unlimitedFPS: Double = 240
    // MARK: Quality
    /// WE's default is none (`config.json` `"msaa": "none"`).
    var antiAliasing = GSAntiAliasingQuality.none
    /// "enabled" draws WE's bloom as the app always has. WE's own UI default is unknown (its
    /// engine reads a missing key as "disabled"; docs/lighting-plan.md §5).
    var postProcessing = GSPostProcessingQuality.enabled
    var textureResolution = GSTextureResolutionQuality.automatic
    /// What the scene target is sized for (`GSRenderResolution`).
    var renderResolution = GSRenderResolution.yourDisplay
    /// "Upscaling" (`GSUpscaling`): off draws the scene at its full size.
    var upscaling = GSUpscaling.off
    /// "Render scale" while upscaling (`GSRenderScale`).
    var renderScale = GSRenderScale.percent75
    /// Effect Detail (`GSSceneDetail`); effects no larger than their layers on screen is the default.
    var sceneDetail = GSSceneDetail.matchDisplay
    /// WE's `reflection` setting (default on): the screen-space reflection copy.
    var reflections = true
    /// WE's `shadows` setting; medium is WE's default.
    var shadows = GSLightingQuality.medium
    /// WE's `volumetrics` setting, on the same scale as `shadows` [?: default taken as shadows'].
    var volumetrics = GSLightingQuality.medium
    /// WE's "Soft shadows (PCSS)" (`pcss`, off by default); it takes effect at high and ultra
    /// shadows only (`SceneRenderSettings.softShadowsActive`).
    var softShadows = false
    /// "Cheaper shadows" (on by default): shadow maps at half WE's size, smoothed by the
    /// comparison filter (`SceneShadowAtlas.mapSize`).
    var cheaperShadows = true
    /// WE's FPS setting: the most frames a second a scene draws. `unlimitedFPS` (the Ultra
    /// preset's, the slider's top) draws at the display's refresh.
    var fps: Double = 30
    /// The user moved the FPS slider themselves rather than through a quality preset: their rate
    /// then wins over the Quality↔Efficiency stop's cap on smooth motion (`FramePacing.Limits`).
    var fpsSetByUser = false
    /// The Quality↔Efficiency slider's stop (`QualityEfficiency`): 1 quality … 5 efficiency.
    var qualityEfficiency = QualityEfficiency.defaultStop
    /// The particle budget per scene (`ParticleBudget`).
    var particleBudget = GSParticleBudget.medium
    /// Web wallpapers render at 1 point per pixel on Retina displays (`WebPageScale`): a quarter
    /// of the pixels for pages that size their canvas by `devicePixelRatio`. Off by default.
    var webStandardResolution = false
    /// Large additive particle systems of 2D scenes draw at half resolution and are added back
    /// (`SceneRenderSettings.reducedResolutionParticles`). Off by default.
    var reducedResolutionParticles = false
    
    var videoReadMode = GSVideoReadMode.fromDisk
}
enum GSProcessPiority: String, CaseIterable, Identifiable, Codable {
    var id: Self { self }
    case normal, belowNormal
}

