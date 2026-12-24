import Foundation

/// Textures the engine binds by uniform name rather than by a material slot. Under
/// `SHADERVERSION` 70 and later (WE defines 82 for every shader, `ShaderPrelude`),
/// `common_pbr_2.h` declares the shadow atlas and the light cookie as `g_TextureShadowAtlas` and
/// `g_TextureLightCookie` (and, with soft shadows, the atlas's depths as
/// `g_TextureShadowAtlasRaw`), which no material or `// {"default": …}` annotation names; older
/// shaders read them through their own `g_Texture6`/`g_Texture7` slots instead.
///
/// Each gets a fixed slot at the top of Metal's 16 sampler slots, so the plans and renderers bind
/// it like any other: `ShaderUniformDeclaration.textureSlot` gives the slot and `defaultTexture`
/// the engine's texture, and `HLSLLinkage` places the sampler there.
enum EngineBoundSampler: String, CaseIterable, Sendable {
    /// Listed before `shadowAtlas`, whose name is its prefix (`builtin`).
    case shadowAtlasRaw = "g_TextureShadowAtlasRaw"
    case shadowAtlas = "g_TextureShadowAtlas"
    case lightCookie = "g_TextureLightCookie"

    var slot: Int {
        switch self {
        case .shadowAtlas: 15
        case .lightCookie: 14
        case .shadowAtlasRaw: 13
        }
    }

    /// The texture the engine binds: the frame's `_rt_shadowAtlas` (`SceneShadowAtlas`) or the
    /// scene's `_alias_lightCookie` (`SceneLightCookie`).
    var texture: String {
        switch self {
        case .shadowAtlas, .shadowAtlasRaw: SceneShadowAtlas.name
        case .lightCookie: SceneLightCookie.name
        }
    }

    /// The engine sampler named `name`; nil for any other name.
    init?(name: String) {
        self.init(rawValue: name)
    }

    /// The engine sampler whose built-in `name` reads (`g_TextureShadowAtlasTexel` and the other
    /// `g_TextureN…` suffixes), with the suffix; nil for any other name.
    static func builtin(_ name: String) -> (sampler: EngineBoundSampler, suffix: String)? {
        for sampler in allCases where name.hasPrefix(sampler.rawValue) {
            let suffix = String(name.dropFirst(sampler.rawValue.count))
            if !suffix.isEmpty { return (sampler, suffix) }
        }
        return nil
    }
}
