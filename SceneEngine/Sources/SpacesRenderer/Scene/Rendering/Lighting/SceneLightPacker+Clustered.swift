import simd

/// Build 27318331's light uniforms, which its `LightingV1` (`LightingV1Clustered`) and
/// `common_pbr_legacy.h` read (docs/lighting-plan.md §2.2).
///
/// Every visible point and spot light, then every tube, goes into one list of
/// `LightingV1Clustered.lightCapacity`, whatever the scene's `lightconfig` says of their types:
/// WE no longer reads those counts. Each element is four vec4s, laid out as the generated code and
/// the legacy header (`Color = premultiplied rgb + exponent, Origin = xyz + radius, Direction = xyz
/// + spot angle scale (tube end point), Extra.x = spot angle bias`) read them:
/// - `g_LCluster_Origin`: position, radius.
/// - `g_LCluster_Color`: colour × intensity, exponent.
/// - `g_LCluster_Direction`: a spot's axis and cone scale; a point's projection scale in `xy`
///   (its cube faces' `cot(fov/2)`); a tube's other end.
/// - `g_LCluster_Extra`: the cone bias, the flags (1 shadow, 2 cookie, 4 a spot's projection),
///   the projection index, the penumbra (`SceneLight.shadowPenumbra`).
///
/// A light with a shadow or a cookie takes the next of `LightingV1Clustered.projectionCapacity`
/// projections (`g_LCluster_Projection`, `…ProjectionTransform`, `…PointProjection`); past them it
/// is drawn without either. The directional lights keep their own arrays: the first
/// `directionalShadow` with three cascades each in `g_LFeature_*`.
extension SceneLightPacker {
    /// The arrays, shadow maps and cookie light the renderer packs: build 27318331's list when
    /// `clustered` (the assets in use by default), the per-type arrays otherwise.
    static func frame(_ lights: [Light], budget: WELightConfig, shadows: Bool, viewForward: SIMD3<Float>,
                      shadowContext: ShadowContext?,
                      clustered: Bool = LightingV1Require.Headers.installed == .clustered)
        -> (arrays: [String: [Float]], shadows: SceneShadowFrame, cookie: String?) {
        if clustered {
            return self.clustered(lights, budget: budget, shadows: shadows, viewForward: viewForward, shadowContext: shadowContext)
        }
        let packed = lightingV1(lights, budget: budget, shadows: shadows, viewForward: viewForward, shadowContext: shadowContext)
        return (packed.arrays, packed.shadows, cookieLight(lights, budget: budget, viewForward: viewForward))
    }

    static func clustered(_ lights: [Light], budget: WELightConfig, shadows: Bool, viewForward: SIMD3<Float>,
                          shadowContext: ShadowContext?) -> (arrays: [String: [Float]], shadows: SceneShadowFrame,
                                                             cookie: String?) {
        var list = ClusteredList(budget: budget, shadows: shadows, shadowContext: shadowContext)
        let visible = sorted(lights, viewForward: viewForward).filter(\.visible)
        for entry in visible where entry.light.kind == .point || entry.light.kind == .spot { list.packPointOrSpot(entry) }
        for entry in visible where entry.light.kind == .tube { list.packTube(entry) }
        for entry in visible where entry.light.kind == .directional { list.packDirectional(entry) }
        list.finish()
        return (list.arrays, list.shadowFrame, list.cookie)
    }

    /// Each clustered uniform's floats per element (`LightingV1Clustered`'s declarations).
    static let clusteredComponents: [String: Int] = [
        "g_LCluster_Origin": 4, "g_LCluster_Color": 4, "g_LCluster_Direction": 4, "g_LCluster_Extra": 4,
        "g_LCluster_Projection": 16, "g_LCluster_ProjectionTransform": 4, "g_LCluster_PointProjection": 4,
        "g_LCluster_Counts": 4, "g_LFeature_ShadowParams": 4,
    ]
}

private struct ClusteredList {
    /// `g_LCluster_Extra.y`'s bits.
    enum Flag {
        static let shadow: Float = 1, cookie: Float = 2, projected: Float = 4
    }

    let budget: WELightConfig
    let shadows: Bool
    let shadowContext: SceneLightPacker.ShadowContext?
    private var origin: [SIMD4<Float>] = []
    private var color: [SIMD4<Float>] = []
    private var direction: [SIMD4<Float>] = []
    private var extra: [SIMD4<Float>] = []
    private var pointSpotCount = 0
    private var projection: [simd_float4x4] = []
    private var pointProjection: [SIMD4<Float>] = []
    /// Colour and direction of the shadowed directionals, then of the plain ones.
    private var shadowedDirectional: [(SIMD4<Float>, SIMD4<Float>)] = []
    private var plainDirectional: [(SIMD4<Float>, SIMD4<Float>)] = []
    private var cascades: [simd_float4x4] = []
    private(set) var shadowFrame = SceneShadowFrame()
    private(set) var cookie: String?
    private var projectionTransform = [SIMD4<Float>](repeating: .zero, count: LightingV1Clustered.projectionCapacity)
    private var cascadeTransform: [SIMD4<Float>] = []
    /// Per cascade: the penumbra and the cascade's depth range over its box size.
    private var cascadeParams: [SIMD4<Float>] = []

    init(budget: WELightConfig, shadows: Bool, shadowContext: SceneLightPacker.ShadowContext?) {
        self.budget = budget
        self.shadows = shadows
        self.shadowContext = shadowContext
        cascadeTransform = [SIMD4<Float>](repeating: .zero, count: 3 * shadowedDirectionals)
    }

    /// Shadowed directionals the shaders unroll (`LIGHTS_DIRECTIONAL_SHADOW`).
    private var shadowedDirectionals: Int { shadows ? budget.directionalShadow : 0 }
    private var hasRoom: Bool { origin.count < LightingV1Clustered.lightCapacity }
    private var shadowQuality: Int { shadows ? shadowContext?.quality ?? 0 : 0 }

    mutating func packPointOrSpot(_ entry: SceneLightPacker.Light) {
        guard hasRoom else { return }
        let light = entry.light
        let position = entry.world.columns.3.xyz
        let shadowed = shadowQuality > 0 && light.castShadow
        let cookied = light.kind == .spot && light.useCookie
        var flags: Float = 0
        var projectionIndex = 0
        var axis = SIMD4<Float>(0, 0, 0, 0)
        var bias: Float = 1
        if light.kind == .spot {
            let cosInner = cos(light.innerCone * SceneLightPacker.radiansPerDegree)
            let cosOuter = cos(light.outerCone * SceneLightPacker.radiansPerDegree)
            // smoothstep(cosOuter, cosInner, c) as smoothstep(0, 1, c·scale + bias); a cone of no
            // width keeps a finite scale, so its edge is a step.
            let scale = 1 / max(cosInner - cosOuter, Float.ulpOfOne)
            axis = SIMD4(entry.world.columns.0.xyz, scale)
            bias = -cosOuter * scale
        }
        if (shadowed || cookied), let index = takeProjection(entry, shadowed: shadowed, cookied: cookied) {
            projectionIndex = index
            flags = (shadowed ? Flag.shadow : 0) + (cookied ? Flag.cookie : 0) + (light.kind == .spot ? Flag.projected : 0)
            // A point's cube faces' x and y scale (`CalculateProjectedCoordsPoint`'s projectionScale).
            if light.kind == .point { axis = SIMD4(projection[index].columns.0.x, projection[index].columns.1.y, 0, 0) }
            if cookied { cookie = entry.id }
        }
        origin.append(SIMD4(position, light.radius))
        color.append(SIMD4(light.color * light.intensity, light.exponent))
        direction.append(axis)
        extra.append(SIMD4(bias, flags, Float(projectionIndex), light.shadowPenumbra))
        pointSpotCount += 1
    }

    mutating func packTube(_ entry: SceneLightPacker.Light) {
        guard hasRoom else { return }
        let light = entry.light
        origin.append(SIMD4(entry.world.columns.3.xyz, light.radius))
        color.append(SIMD4(light.color * light.intensity, light.exponent))
        direction.append(SIMD4((entry.world * SIMD4(light.controlPoint, 1)).xyz, 0))
        extra.append(SIMD4(1, 0, 0, 0))
    }

    mutating func packDirectional(_ entry: SceneLightPacker.Light) {
        let light = entry.light
        // Toward the light: the negated local +X.
        let values = (SIMD4(light.color * light.intensity, 1), SIMD4(-entry.world.columns.0.xyz, 0))
        guard shadows, light.castShadow, shadowedDirectional.count < shadowedDirectionals else {
            if plainDirectional.count < budget.directional - shadowedDirectionals { plainDirectional.append(values) }
            return
        }
        shadowedDirectional.append(values)
        // `g_LFeature_ShadowParams` (0x14018934c…0x14018938a), whatever the shadows setting.
        cascadeParams += SceneShadowViews.cascadePairs(light.cascadeDistances).map {
            SIMD4(light.shadowPenumbra, $0.y / $0.x, 0, 0)
        }
        guard let context = shadowContext, context.quality > 0 else {
            cascades += [simd_float4x4](repeating: simd_float4x4(), count: 3)
            return
        }
        let size = SceneShadowAtlas.mapSize(quality: context.quality, reduced: context.reduced)
        for view in SceneShadowViews.cascades(world: entry.world, distances: light.cascadeDistances, mapSize: size,
                                              eye: context.eye, forward: context.forward,
                                              orthographic: context.orthographic) {
            shadowFrame.maps.append(SceneShadowMap(kind: .cascade, lightID: entry.id, size: size,
                                                   renderViews: [SceneShadowViews.biased(view, by: SceneShadowViews.spotBias)],
                                                   transformIndex: cascades.count))
            cascades.append(view)
        }
    }

    /// The next projection for a shadow or cookie light, and its map when it is shadowed; nil when
    /// every projection is taken.
    private mutating func takeProjection(_ entry: SceneLightPacker.Light, shadowed: Bool, cookied: Bool) -> Int? {
        guard projection.count < LightingV1Clustered.projectionCapacity, let context = shadowContext else { return nil }
        let index = projection.count
        let light = entry.light
        let size = SceneShadowAtlas.mapSize(quality: max(context.quality, 1), reduced: context.reduced)
        if light.kind == .point {
            let view = SceneShadowViews.pointProjection(light, quality: max(context.quality, 1), orthographic: context.orthographic,
                                                        softShadowMapSize: context.softShadows ? size : nil)
            let info = SceneShadowViews.projectionInfo(view)
            // Only the face scale is read from it (`packPointOrSpot`); the shaders project with
            // the transform and the projection info.
            projection.append(view)
            pointProjection.append(info)
            shadowFrame.pointProjections[entry.id] = info
            shadowFrame.maps.append(SceneShadowMap(
                kind: .point, lightID: entry.id, size: size,
                renderViews: SceneShadowViews.pointRenderViews(projection: view, origin: entry.world.columns.3.xyz),
                transformIndex: index))
            return index
        }
        let view = SceneShadowViews.spot(light, world: entry.world, orthographic: context.orthographic)
        projection.append(view)
        // The perspective's alone (0x14028de72): the soft shadows' `LinearizeShadowDepth` turns
        // the map's depths back into distances from the light with it.
        pointProjection.append(SceneShadowViews.projectionInfo(
            SceneVolumetricLight.spotPerspective(light: light, orthographic: context.orthographic)))
        if shadowed {
            shadowFrame.maps.append(SceneShadowMap(kind: .spot, lightID: entry.id, size: size,
                                                   renderViews: [SceneShadowViews.biased(view, by: SceneShadowViews.spotBias)],
                                                   transformIndex: index))
        }
        return index
    }

    /// The atlas layout and each map's rectangle.
    mutating func finish() {
        guard let context = shadowContext else { return }
        shadowFrame.layOut(minimumExtent: context.atlasExtent)
        for map in shadowFrame.maps {
            let transform = map.transform(extent: shadowFrame.extent)
            if map.kind == .cascade {
                cascadeTransform[map.transformIndex] = transform
            } else {
                projectionTransform[map.transformIndex] = transform
            }
            shadowFrame.lightTransforms[map.lightID] = transform
        }
    }

    var arrays: [String: [Float]] {
        let capacity = LightingV1Clustered.lightCapacity
        func padded(_ values: [SIMD4<Float>], to count: Int) -> [Float] {
            (values + [SIMD4<Float>](repeating: .zero, count: max(0, count - values.count))).flatMap { [$0.x, $0.y, $0.z, $0.w] }
        }
        func matrices(_ values: [simd_float4x4], to count: Int) -> [Float] {
            padded(values.flatMap { [$0.columns.0, $0.columns.1, $0.columns.2, $0.columns.3] }, to: 4 * count)
        }
        let projections = LightingV1Clustered.projectionCapacity
        var result: [String: [Float]] = [
            "g_LCluster_Origin": padded(origin, to: capacity),
            "g_LCluster_Color": padded(color, to: capacity),
            "g_LCluster_Direction": padded(direction, to: capacity),
            "g_LCluster_Extra": padded(extra, to: capacity),
            "g_LCluster_Projection": matrices(projection, to: projections),
            "g_LCluster_ProjectionTransform": padded(projectionTransform, to: projections),
            "g_LCluster_PointProjection": padded(pointProjection, to: projections),
            "g_LCluster_Counts": [Float(pointSpotCount), Float(origin.count - pointSpotCount), 0, 0],
        ]
        if budget.directional > 0 {
            // A slot no light took gets the direction (0, 1, 0) and no colour, as the per-type
            // packer's do.
            let unused = (SIMD4<Float>.zero, SIMD4<Float>(0, 1, 0, 0))
            func group(_ values: [(SIMD4<Float>, SIMD4<Float>)], _ count: Int) -> [(SIMD4<Float>, SIMD4<Float>)] {
                values + Array(repeating: unused, count: max(0, count - values.count))
            }
            let slots = group(shadowedDirectional, shadowedDirectionals)
                + group(plainDirectional, budget.directional - shadowedDirectionals)
            result["g_LDirectional_Color"] = padded(slots.map(\.0), to: budget.directional)
            result["g_LDirectional_Direction"] = padded(slots.map(\.1), to: budget.directional)
        }
        let cascadeCount = 3 * shadowedDirectionals
        if cascadeCount > 0 {
            result["g_LFeature_ShadowProjection"] = matrices(cascades, to: cascadeCount)
            result["g_LFeature_ShadowProjectionTransform"] = padded(cascadeTransform, to: cascadeCount)
            // The soft shadows' (PCSS) parameters, which only `SHADOW_PCSS_ENABLED` reads.
            result["g_LFeature_ShadowParams"] = padded(cascadeParams, to: cascadeCount)
        }
        return result
    }
}

private extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
