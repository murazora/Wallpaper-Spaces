import Foundation

/// Build 27318331's `#require LightingV1` (`wallpaper64.exe`'s generator at 0x1402a2950): every
/// point, spot and tube light is read from one list, `g_LCluster_*`, which the engine fills each
/// frame (`SceneLightPacker.clustered`), so the source no longer depends on how many of each type
/// a scene has. Only the directional lights are still unrolled, the first
/// `LIGHTS_DIRECTIONAL_SHADOW` with three cascades.
///
/// This is WE's GLSL output: without `HLSL` the generator reads the list linearly, sized for 32
/// lights and 8 shadow or cookie projections (0x1402a2e0f, 0x1402a3332), where its HLSL output
/// looks lights up in a screen-space cluster grid (`g_LClusterData`) of up to 256. Every string is
/// verbatim from the binary.
enum LightingV1Clustered {
    /// `g_LCluster_Origin` … `g_LCluster_Extra`: the points and spots, then the tubes.
    static let lightCapacity = 32
    /// `g_LCluster_Projection`, `…ProjectionTransform` and `…PointProjection`: one per light with a
    /// shadow or a cookie.
    static let projectionCapacity = 8

    /// The source for `combos`. The caller has checked `LIGHTING`.
    static func source(combos: [String: Int]) -> String {
        // Shadows: `LIGHTS_SHADOW_MAPPING_QUALITY` set and not 0 (0x1402a2b05); the puppet's
        // receiver bias only with shadows (0x1402a2bb4).
        let shadows = (combos["LIGHTS_SHADOW_MAPPING_QUALITY"] ?? 0) != 0
        let puppet = shadows && (combos["PUPPET_VIRTUAL_DEPTH"] ?? 0) != 0
        let directional = combos["LIGHTS_DIRECTIONAL"] ?? 0
        let directionalShadow = shadows ? combos["LIGHTS_DIRECTIONAL_SHADOW"] ?? 0 : 0
        return declarations(shadows: shadows, directional: directional, directionalShadow: directionalShadow)
            + lights(shadows: shadows, puppet: puppet)
            + directionals(directional, shadowed: directionalShadow, puppet: puppet)
            + Text.end
    }

    private static func array(_ declaration: String, _ count: Int) -> String {
        declaration + String(count) + Text.arrayClose
    }

    private static func declarations(shadows: Bool, directional: Int, directionalShadow: Int) -> String {
        var out = array(Text.clusterOrigin, lightCapacity) + array(Text.clusterColor, lightCapacity)
            + array(Text.clusterDirection, lightCapacity) + array(Text.clusterExtra, lightCapacity)
            + array(Text.clusterProjection, projectionCapacity)
        if shadows {
            out += array(Text.clusterProjectionTransform, projectionCapacity)
                + array(Text.clusterPointProjection, projectionCapacity)
        }
        out += Text.counts
        if directional != 0 {
            out += array(Text.directionalColor, directional) + array(Text.directionalDirection, directional)
        }
        let cascades = 3 * directionalShadow
        if cascades != 0 {
            out += array(Text.shadowProjection, cascades) + array(Text.shadowProjectionTransform, cascades)
                + array(Text.shadowParams, cascades)
        }
        return out
    }

    /// The signature, then the loops over the point and spot lights and over the tubes.
    private static func lights(shadows: Bool, puppet: Bool) -> String {
        var out = puppet ? Text.puppetBias + Text.signature + Text.puppetParameters : Text.signature
        out += Text.parameters + (puppet ? Text.puppetShadowWorldPos : Text.shadowWorldPos) + Text.lightAndNoise
        if shadows { out += Text.shadowDerivatives }
        out += Text.linearCounts + Text.pointSpotLoop + Text.linearPointSpotIndex + Text.pointSpotLight + Text.lightFlags
        if shadows {
            out += Text.shadowOrCookie + Text.projectedOpen + Text.projectedDerivatives + Text.projectedCookie
                + (puppet ? Text.puppetSpotShadow : Text.spotShadow) + Text.projectedClose
                + (puppet ? Text.puppetPointShadow : Text.pointShadow)
        } else {
            out += Text.cookieOnly + Text.projectedOpen + Text.projectedCookie + Text.projectedClose
        }
        return out + Text.flagsClose + Text.pointSpotAccumulate + Text.linearTubeIndex + Text.tubeLight + Text.blockClose
    }

    /// Light `i`'s cascades are `3i` to `3i + 2` (0x1402a43fe).
    private static func directionals(_ count: Int, shadowed: Int, puppet: Bool) -> String {
        var out = puppet && shadowed != 0 ? Text.unbiasedShadowWorldPos : ""
        for index in stride(from: 0, to: shadowed, by: 1) {
            out += Text.directionalOpen + String(index) + Text.shadowedDirectionalOpen
            if puppet { out += Text.puppetDirectionalBias }
            out += Text.cascade1 + String(3 * index) + Text.cascade2 + String(3 * index + 1)
                + Text.cascade3 + String(3 * index + 2) + Text.cascadeEnd + Text.cascades
                + Text.shadowedDirectionalAccumulate
        }
        for index in stride(from: shadowed, to: count, by: 1) {
            out += Text.directionalOpen + String(index) + Text.plainDirectional
        }
        return out
    }
}

private enum Text {
    static let clusterOrigin = "uniform vec4 g_LCluster_Origin["
    static let clusterColor = "uniform vec4 g_LCluster_Color["
    static let clusterDirection = "uniform vec4 g_LCluster_Direction["
    static let clusterExtra = "uniform vec4 g_LCluster_Extra["
    static let clusterProjection = "uniform mat4 g_LCluster_Projection["
    static let clusterProjectionTransform = "uniform vec4 g_LCluster_ProjectionTransform["
    static let clusterPointProjection = "uniform vec4 g_LCluster_PointProjection["
    static let counts = "uniform vec4 g_LCluster_Counts;\n"
    static let directionalColor = "uniform vec4 g_LDirectional_Color["
    static let directionalDirection = "uniform vec4 g_LDirectional_Direction["
    static let shadowProjection = "uniform mat4 g_LFeature_ShadowProjection["
    static let shadowProjectionTransform = "uniform vec4 g_LFeature_ShadowProjectionTransform["
    static let shadowParams = "uniform vec4 g_LFeature_ShadowParams["
    static let arrayClose = "];\n"
    static let puppetBias = "vec3 ApplyPuppetShadowReceiverBias(vec3 shadowWorldPos, vec3 worldToLightDirection, float shadowReceiverBias)\n{\n\treturn shadowWorldPos + worldToLightDirection * shadowReceiverBias;\n}\n\n"
    static let signature = "vec3 PerformLighting_V1(vec3 worldPos, "
    static let puppetParameters = "vec3 inputShadowWorldPos, float shadowReceiverBias, "
    static let parameters = "vec3 color, vec3 normal, vec3 viewVector, vec3 specularTint, vec3 ambient, float roughness, float metallic)\n{\n"
    static let puppetShadowWorldPos = "\tvec3 shadowWorldPos = inputShadowWorldPos;\n"
    static let shadowWorldPos = "\tvec3 shadowWorldPos = worldPos;\n"
    static let lightAndNoise = "\tvec3 light = CAST3(0.0);\n\tvec2 shadowNoisePosition = CAST2(0.0);\n"
    static let shadowDerivatives = "\tvec3 shadowWorldPosDx = CAST3(0.0);\n\tvec3 shadowWorldPosDy = CAST3(0.0);\n#if SHADOW_PCSS_ACTIVE\n\tshadowWorldPosDx = ddx(shadowWorldPos);\n\tshadowWorldPosDy = ddy(shadowWorldPos);\n#endif\n"
    static let linearCounts = "{\n\tshadowNoisePosition = gl_FragCoord.xy;\n\tuint pointSpotCount = uint(g_LCluster_Counts.x);\n\tuint tubeCount = uint(g_LCluster_Counts.y);\n"
    static let pointSpotLoop = "\tHINT_LOOP\n\tfor (uint pointSpotIndex = 0u; pointSpotIndex < pointSpotCount; ++pointSpotIndex)\n\t{\n"
    static let linearPointSpotIndex = "\t\tuint lightIndex = pointSpotIndex;\n"
    static let pointSpotLight = "\t\tvec4 lightOrigin = g_LCluster_Origin[lightIndex];\n\t\tvec4 lightColor = g_LCluster_Color[lightIndex];\n\t\tvec4 lightDirection = g_LCluster_Direction[lightIndex];\n\t\tvec4 lightExtra = g_LCluster_Extra[lightIndex];\n\n\t\tvec3 lightDelta = lightOrigin.xyz - worldPos;\n#if SHADOW_PCSS_ACTIVE\n\t\tfloat distanceSquared = dot(lightDelta, lightDelta);\n\n\t\t// Keep normalization finite when the light is at the receiver position.\n\t\tfloat inverseLightDistance = rsqrt(max(distanceSquared, 1.0e-20));\n\t\tfloat lightDistance = distanceSquared * inverseLightDistance;\n\t\tvec3 normalizedLightDelta = lightDelta * inverseLightDistance;\n\t\tfloat dNL = GetShadowLightNormalFactor(normal, normalizedLightDelta);\n\t\tif (dNL <= 0.0)\n\t\t\tcontinue;\n\n\t\tfloat spotCookie = -dot(normalizedLightDelta, lightDirection.xyz);\n#else\n\t\tfloat spotCookie = -dot(normalize(lightDelta), lightDirection.xyz);\n#endif\n\t\tspotCookie = smoothstep(0.0, 1.0, spotCookie * lightDirection.w + lightExtra.x);\n#if SHADOW_PCSS_ACTIVE\n\t\tif (spotCookie <= 0.0)\n\t\t\tcontinue;\n\n#endif\n\t\tvec3 clusterColor = lightColor.rgb * spotCookie;\n\t\tfloat shadowFactor = 1.0;\n"
    static let lightFlags = "\n\t\tuint lightFlags = uint(lightExtra.y);\n"
    static let shadowOrCookie = "\t\tif ((lightFlags & 3u) != 0u)\n"
    static let cookieOnly = "\t\tif ((lightFlags & 2u) != 0u)\n"
    static let projectedOpen = "\t\t{\n\t\t\tuint projectionIndex = uint(lightExtra.z);\n\t\t\tif ((lightFlags & 4u) != 0u)\n\t\t\t{\n\t\t\t\tvec3 projectedCoords = CalculateProjectedCoords(worldPos, g_LCluster_Projection[projectionIndex]);\n"
    static let projectedDerivatives = "\t\t\t\tvec3 projectedCoordsDx = CAST3(0.0);\n\t\t\t\tvec3 projectedCoordsDy = CAST3(0.0);\n"
    static let projectedCookie = "\t\t\t\tif ((lightFlags & 2u) != 0u)\n\t\t\t\t{\n\t\t\t\t\tvec2 cookieInside = step(abs(projectedCoords.xy - CAST2(0.5)), CAST2(0.5));\n\t\t\t\t\tclusterColor *= texSample2DLod(g_TextureLightCookie, projectedCoords.xy, 0.0).rgb * (cookieInside.x * cookieInside.y);\n\t\t\t\t}\n"
    static let puppetSpotShadow = "\t\t\t\tif ((lightFlags & 1u) != 0u)\n\t\t\t\t{\n\t\t\t\t\tvec3 shadowReceiverWorldPos = ApplyPuppetShadowReceiverBias(shadowWorldPos, normalize(lightOrigin.xyz - shadowWorldPos), shadowReceiverBias);\n\t\t\t\t\tvec3 shadowProjectedCoords = CalculateProjectedCoords(shadowReceiverWorldPos, g_LCluster_Projection[projectionIndex]);\n#if SHADOW_PCSS_ACTIVE\n\t\t\t\t\tprojectedCoordsDx = CalculateProjectedCoords(shadowReceiverWorldPos + shadowWorldPosDx, g_LCluster_Projection[projectionIndex]) - shadowProjectedCoords;\n\t\t\t\t\tprojectedCoordsDy = CalculateProjectedCoords(shadowReceiverWorldPos + shadowWorldPosDy, g_LCluster_Projection[projectionIndex]) - shadowProjectedCoords;\n#endif\n\t\t\t\t\tshadowFactor = PerformShadowMapping(shadowProjectedCoords, g_LCluster_ProjectionTransform[projectionIndex], g_LCluster_PointProjection[projectionIndex], lightExtra.w, shadowNoisePosition, projectedCoordsDx, projectedCoordsDy);\n\t\t\t\t}\n"
    static let spotShadow = "\t\t\t\tif ((lightFlags & 1u) != 0u)\n\t\t\t\t{\n#if SHADOW_PCSS_ACTIVE\n\t\t\t\t\tprojectedCoordsDx = CalculateProjectedCoords(worldPos + shadowWorldPosDx, g_LCluster_Projection[projectionIndex]) - projectedCoords;\n\t\t\t\t\tprojectedCoordsDy = CalculateProjectedCoords(worldPos + shadowWorldPosDy, g_LCluster_Projection[projectionIndex]) - projectedCoords;\n#endif\n\t\t\t\t\tshadowFactor = PerformShadowMapping(projectedCoords, g_LCluster_ProjectionTransform[projectionIndex], g_LCluster_PointProjection[projectionIndex], lightExtra.w, shadowNoisePosition, projectedCoordsDx, projectedCoordsDy);\n\t\t\t\t}\n"
    static let projectedClose = "\t\t\t}\n"
    static let puppetPointShadow = "\t\t\telse\n\t\t\t{\n\t\t\t\tvec3 shadowReceiverWorldPos = ApplyPuppetShadowReceiverBias(shadowWorldPos, normalize(lightOrigin.xyz - shadowWorldPos), shadowReceiverBias);\n\t\t\t\tvec4 projectedCoords = CalculateProjectedCoordsPoint(shadowReceiverWorldPos, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tvec3 projectedCoordsDx = CAST3(0.0);\n\t\t\t\tvec3 projectedCoordsDy = CAST3(0.0);\n#if SHADOW_PCSS_ACTIVE\n\t\t\t\tvec4 projectedCoordsOffsetX = CalculateProjectedCoordsPoint(shadowReceiverWorldPos + shadowWorldPosDx, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tvec4 projectedCoordsOffsetY = CalculateProjectedCoordsPoint(shadowReceiverWorldPos + shadowWorldPosDy, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tprojectedCoordsDx = projectedCoordsOffsetX.xyz - projectedCoords.xyz;\n\t\t\t\tprojectedCoordsDy = projectedCoordsOffsetY.xyz - projectedCoords.xyz;\n#endif\n\t\t\t\tshadowFactor = PerformPointShadowMapping(projectedCoords, g_LCluster_ProjectionTransform[projectionIndex], g_LCluster_PointProjection[projectionIndex], lightExtra.w, shadowNoisePosition, projectedCoordsDx, projectedCoordsDy);\n\t\t\t}\n"
    static let pointShadow = "\t\t\telse\n\t\t\t{\n\t\t\t\tvec4 projectedCoords = CalculateProjectedCoordsPoint(shadowWorldPos, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tvec3 projectedCoordsDx = CAST3(0.0);\n\t\t\t\tvec3 projectedCoordsDy = CAST3(0.0);\n#if SHADOW_PCSS_ACTIVE\n\t\t\t\tvec4 projectedCoordsOffsetX = CalculateProjectedCoordsPoint(shadowWorldPos + shadowWorldPosDx, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tvec4 projectedCoordsOffsetY = CalculateProjectedCoordsPoint(shadowWorldPos + shadowWorldPosDy, lightOrigin.xyz, lightDirection.xy, g_LCluster_PointProjection[projectionIndex], g_LCluster_ProjectionTransform[projectionIndex]);\n\t\t\t\tprojectedCoordsDx = projectedCoordsOffsetX.xyz - projectedCoords.xyz;\n\t\t\t\tprojectedCoordsDy = projectedCoordsOffsetY.xyz - projectedCoords.xyz;\n#endif\n\t\t\t\tshadowFactor = PerformPointShadowMapping(projectedCoords, g_LCluster_ProjectionTransform[projectionIndex], g_LCluster_PointProjection[projectionIndex], lightExtra.w, shadowNoisePosition, projectedCoordsDx, projectedCoordsDy);\n\t\t\t}\n"
    static let flagsClose = "\t\t}\n"
    static let pointSpotAccumulate = "\n#if SHADOW_PCSS_ACTIVE\n\t\tlight += ComputePBRLightShadow(normal, normalizedLightDelta, viewVector, color, clusterColor, lightOrigin.w, lightColor.w, specularTint, ambient, roughness, metallic, shadowFactor, lightDistance, dNL);\n#else\n\t\tlight += ComputePBRLightShadow(normal, lightDelta, viewVector, color, clusterColor, lightOrigin.w, lightColor.w, specularTint, ambient, roughness, metallic, shadowFactor);\n#endif\n\t}\n\n\tHINT_LOOP\n\tfor (uint tubeIndex = 0u; tubeIndex < tubeCount; ++tubeIndex)\n\t{\n"
    static let linearTubeIndex = "\t\tuint lightIndex = pointSpotCount + tubeIndex;\n"
    static let tubeLight = "\t\tvec4 lightOrigin = g_LCluster_Origin[lightIndex];\n\t\tvec4 lightColor = g_LCluster_Color[lightIndex];\n\t\tvec4 lightDirection = g_LCluster_Direction[lightIndex];\n\n\t\tvec3 lightDelta = PointSegmentDelta(worldPos, lightOrigin.xyz, lightDirection.xyz);\n\t\tlight += ComputePBRLightShadow(normal, lightDelta, viewVector, color, lightColor.rgb, lightOrigin.w, lightColor.w, specularTint, ambient, roughness, metallic, 1.0);\n\t}\n"
    static let blockClose = "}\n"
    static let unbiasedShadowWorldPos = "\tvec3 unbiasedShadowWorldPos = shadowWorldPos;\n"
    static let directionalOpen = "{\n\tconst uint i = "
    static let shadowedDirectionalOpen = "u;\n#if SHADOW_PCSS_ACTIVE\n\tfloat dNL = GetShadowLightNormalFactor(normal, g_LDirectional_Direction[i].xyz);\n\tif (dNL > 0.0)\n#endif\n\t{\n"
    static let puppetDirectionalBias = "\t\tshadowWorldPos = ApplyPuppetShadowReceiverBias(unbiasedShadowWorldPos, g_LDirectional_Direction[i].xyz, shadowReceiverBias);\n"
    static let cascade1 = "\t\tconst uint p1 = "
    static let cascade2 = "u;\n\t\tconst uint p2 = "
    static let cascade3 = "u;\n\t\tconst uint p3 = "
    static let cascadeEnd = "u;\n"
    static let cascades = "\t\tvec4 projectedCoords1 = CalculateProjectedCoordsCascades(shadowWorldPos, g_LFeature_ShadowProjection[p1]);\n\t\tvec4 projectedCoords2 = CalculateProjectedCoordsCascades(shadowWorldPos, g_LFeature_ShadowProjection[p2]);\n\t\tvec4 projectedCoords3 = CalculateProjectedCoordsCascades(shadowWorldPos, g_LFeature_ShadowProjection[p3]);\n\t\tprojectedCoords1.xyz = mix(projectedCoords1.xyz, projectedCoords2.xyz, projectedCoords1.w);\n\t\tprojectedCoords1.xyz = mix(projectedCoords1.xyz, projectedCoords3.xyz, projectedCoords2.w);\n\t\tvec3 projectedCoordsDx = CAST3(0.0);\n\t\tvec3 projectedCoordsDy = CAST3(0.0);\n\n\t\t// Match the coordinate selection: cascade 3 wins when cascade 2 is outside.\n\t\tuint projectionIndex;\n\t\tif (projectedCoords2.w >= 0.5)\n\t\t{\n\t\t\tprojectionIndex = p3;\n\t\t}\n\t\telse if (projectedCoords1.w >= 0.5)\n\t\t{\n\t\t\tprojectionIndex = p2;\n\t\t}\n\t\telse\n\t\t{\n\t\t\tprojectionIndex = p1;\n\t\t}\n\n#if SHADOW_PCSS_ACTIVE\n\t\tprojectedCoordsDx = CalculateDirectionalShadowProjectedDelta(shadowWorldPosDx, g_LFeature_ShadowProjection[projectionIndex]);\n\t\tprojectedCoordsDy = CalculateDirectionalShadowProjectedDelta(shadowWorldPosDy, g_LFeature_ShadowProjection[projectionIndex]);\n#endif\n\t\tvec4 uvTransforms = g_LFeature_ShadowProjectionTransform[projectionIndex];\n\t\tvec4 shadowParams = g_LFeature_ShadowParams[projectionIndex];\n\t\tfloat shadowFactor = max(projectedCoords3.w, PerformDirectionalShadowMapping(projectedCoords1.xyz, uvTransforms, shadowParams, shadowNoisePosition, projectedCoordsDx, projectedCoordsDy));\n\t\tshadowFactor = mix(shadowFactor, 1.0, projectedCoords2.w * CalculateLastShadowCascadeFade(projectedCoords3.xy));\n"
    static let shadowedDirectionalAccumulate = "#if SHADOW_PCSS_ACTIVE\n\t\tlight += ComputePBRLightShadowInfinite(normal, g_LDirectional_Direction[i].xyz, viewVector, color, g_LDirectional_Color[i].rgb, specularTint, ambient, roughness, metallic, shadowFactor, dNL);\n#else\n\t\tlight += ComputePBRLightShadowInfinite(normal, g_LDirectional_Direction[i].xyz, viewVector, color, g_LDirectional_Color[i].rgb, specularTint, ambient, roughness, metallic, shadowFactor);\n#endif\n\t}\n}\n"
    static let plainDirectional = "u;\n\tlight += ComputePBRLightShadowInfinite(normal, g_LDirectional_Direction[i].xyz, viewVector, color, g_LDirectional_Color[i].rgb, specularTint, ambient, roughness, metallic, 1.0);\n}\n"
    static let end = "\treturn light;\n}\n"
}
