import Foundation

enum ShaderStage: String, CaseIterable, Sendable {
    case vertex = "vert"
    case fragment = "frag"
}

/// `// [COMBO] {"combo":"MASK","default":0,...}`: a preprocessor switch the shader declares.
struct ShaderComboDeclaration: Equatable, Sendable {
    let name: String
    let defaultValue: Int
}

/// A `uniform` declaration and its trailing `// {...}` annotation.
/// Unchecked: `annotation` is JSONSerialization output (strings, numbers, arrays, dictionaries),
/// set once when the source is parsed and never mutated.
struct ShaderUniformDeclaration: @unchecked Sendable {
    let type: String
    let name: String
    let arrayCount: Int?
    let annotation: [String: Any]

    /// The key `constantshadervalues` use for this uniform.
    var materialKey: String? { annotation["material"] as? String }
    /// Set when the sampler switches a combo on while a texture is bound (e.g. `MASK`).
    var combo: String? { annotation["combo"] as? String }
    /// The combos of a PBR mask's channels (`"components"`, r first: `METALLIC_MAP`,
    /// `ROUGHNESS_MAP`, `REFLECTION_MAP`, `EMISSIVE_MAP` on the image and model shaders). WE
    /// switches component k on when the bound texture's `.tex` flags have bit 20 + k, which the
    /// editor sets for each channel painted (0x14016c800).
    var componentCombos: [String] {
        (annotation["components"] as? [Any] ?? []).map { ($0 as? [String: Any])?["combo"] as? String ?? "" }
    }
    /// `util/noise` etc.: what fills the slot when nothing else does; an engine-bound sampler's
    /// texture (`EngineBoundSampler`) when it names none.
    var defaultTexture: String? {
        annotation["default"] as? String ?? (isSampler ? EngineBoundSampler(name: name)?.texture : nil)
    }
    /// `"formatcombo": true`: the engine sets `TEX<n>FORMAT` to the format of the slot's texture.
    var isFormatCombo: Bool { (annotation["formatcombo"] as? NSNumber)?.boolValue == true }
    var isSampler: Bool { type.hasPrefix("sampler") }

    /// `g_TextureN` → N; an engine-bound sampler (`g_TextureShadowAtlas`) → its fixed slot.
    var textureSlot: Int? {
        guard isSampler, name.hasPrefix("g_Texture") else { return nil }
        if let engine = EngineBoundSampler(name: name) { return engine.slot }
        return Int(name.dropFirst("g_Texture".count))
    }
    /// A sampler the engine binds by name (`EngineBoundSampler`), which WE's editor doesn't list.
    var isEngineBound: Bool { isSampler && EngineBoundSampler(name: name) != nil }
}

extension ShaderUniformDeclaration {
    /// Appended to a fragment-stage uniform that is split from the vertex stage's (`stageLocalNames`).
    static let fragmentSuffix = "_weFragment"

    /// Uniforms both stages declare differently: another type, material key or default. WE's
    /// stages have constant buffers of their own, so each reads its own declaration's value;
    /// foliage sway's `g_Speed` is `speed` (default 1) in the vertex stage and `speeduv`
    /// (default 5) in the fragment stage. Ours share one block, so the fragment stage's copy is
    /// renamed (`fragmentSuffix`) by `HLSLLinkage`.
    static func stageLocalNames(vertex: [ShaderUniformDeclaration], fragment: [ShaderUniformDeclaration]) -> Set<String> {
        var names = Set<String>()
        for uniform in fragment where !uniform.isSampler {
            guard let other = vertex.first(where: { $0.name == uniform.name && !$0.isSampler }) else { continue }
            let differs = other.type != uniform.type || other.arrayCount != uniform.arrayCount
                || other.materialKey != uniform.materialKey
                || other.annotation["default"].map { "\($0)" } != uniform.annotation["default"].map { "\($0)" }
            if differs { names.insert(uniform.name) }
        }
        return names
    }

    /// Both stages' uniforms (samplers left out), the first declaration of a name winning, with
    /// the fragment stage's copy of a split name (`stageLocalNames`) as `<name>_weFragment`.
    static func merged(vertex: [ShaderUniformDeclaration], fragment: [ShaderUniformDeclaration]) -> [ShaderUniformDeclaration] {
        let split = stageLocalNames(vertex: vertex, fragment: fragment)
        var result: [ShaderUniformDeclaration] = []
        for uniform in vertex where !uniform.isSampler && !result.contains(where: { $0.name == uniform.name }) {
            result.append(uniform)
        }
        for uniform in fragment where !uniform.isSampler {
            let name = split.contains(uniform.name) ? uniform.name + fragmentSuffix : uniform.name
            guard !result.contains(where: { $0.name == name }) else { continue }
            result.append(ShaderUniformDeclaration(type: uniform.type, name: name, arrayCount: uniform.arrayCount,
                                                   annotation: uniform.annotation))
        }
        return result
    }
}

/// One WE shader stage with its includes inlined and its declarations parsed.
struct ShaderSource: Sendable {
    let stage: ShaderStage
    /// Relative path as WE names it, e.g. `shaders/effects/shake.frag`.
    let path: String
    let text: String
    let combos: [ShaderComboDeclaration]
    let uniforms: [ShaderUniformDeclaration]

    var samplers: [ShaderUniformDeclaration] { uniforms.filter(\.isSampler) }

    /// Shared by copies of this source, so every variant of it reuses one analysis.
    private let preludeAnalysisCache = PreludeAnalysisCache()

    /// `ShaderPrelude.SourceAnalysis` of `text`, computed on first use.
    var preludeAnalysis: ShaderPrelude.SourceAnalysis { preludeAnalysisCache.value(for: text) }

    /// `text` for one variant: each `#require LightingV1` replaced by the source WE generates for
    /// `combos` (`LightingV1Require`).
    func text(combos: [String: Int]) -> String {
        ShaderSourceLoader.expandRequires(in: text, combos: combos)
    }
}

/// Holds one source's prelude analysis. Thread-safe: `lock` owns `analysis`.
private final class PreludeAnalysisCache: @unchecked Sendable {
    private let lock = NSLock()
    private var analysis: ShaderPrelude.SourceAnalysis?

    func value(for text: String) -> ShaderPrelude.SourceAnalysis {
        lock.withLock {
            if let analysis { return analysis }
            let computed = ShaderPrelude.SourceAnalysis(source: text)
            analysis = computed
            return computed
        }
    }
}

enum ShaderSourceError: Error, CustomStringConvertible {
    case notFound(String)
    case unreadable(String)
    case missingInclude(String, in: String)

    var description: String {
        switch self {
        case .notFound(let path): return "shader not found: \(path)"
        case .unreadable(let path): return "shader is not UTF-8: \(path)"
        case .missingInclude(let name, let path): return "include \(name) not found for \(path)"
        }
    }
}

/// Finds and prepares shader sources. Roots are searched in order, so a wallpaper's own copy of a
/// shader wins over the Wallpaper Engine install (library copies of built-ins can be older).
struct ShaderSourceLoader {
    /// Reads a path relative to an asset root; the first root that has it wins.
    let readFile: (String) -> Data?
    /// Shares the parse of a text loaded before (`ShaderSourceMemo`); nil parses every load.
    let memo: ShaderSourceMemo?

    init(readFile: @escaping (String) -> Data?, memo: ShaderSourceMemo? = nil) {
        self.readFile = readFile
        self.memo = memo
    }

    init(roots: [URL]) {
        self.init(readFile: { path in
            for root in roots {
                do {
                    if let data = try AssetPathResolver.data(path, in: root) { return data }
                } catch {
                    OWELog.error(.shader, "Failed to read shader \(path) in \(root.path): \(error)")
                }
            }
            return nil
        })
    }

    func load(_ path: String, stage: ShaderStage) throws -> ShaderSource {
        let file = path.hasSuffix(".\(stage.rawValue)") ? path : "\(path).\(stage.rawValue)"
        let text = try read(candidates: [file, "shaders/\(file)"], label: file)
        // A built-in effect's shaders sit in its own folder (`effects/<name>/shaders/…`), which WE
        // reads as an asset root: its includes are found there too (`fluidsimulation_cursor.h`).
        let ownShaders = file.range(of: "/shaders/").map { String(file[..<$0.upperBound]) }
        let expanded = try Self.inlineIncludes(in: text, path: file) { name in
            try read(candidates: ["shaders/\(name)", name] + (ownShaders.map { ["\($0)\(name)"] } ?? []), label: name)
        }
        if let memo { return memo.source(stage: stage, path: file, text: expanded) }
        return ShaderSource(stage: stage, path: file, text: expanded,
                            combos: Self.parseCombos(expanded), uniforms: Self.parseUniforms(expanded))
    }

    private func read(candidates: [String], label: String) throws -> String {
        for candidate in candidates {
            guard let data = readFile(candidate) else { continue }
            guard let text = String(data: data, encoding: .utf8) else { throw ShaderSourceError.unreadable(candidate) }
            return text
        }
        throw ShaderSourceError.notFound(label)
    }

    // MARK: - Includes

    private static let includePattern = try! NSRegularExpression(pattern: #"(?m)^[ \t]*#include[ \t]+"([^"]+)"[^\n]*$"#)
    private static let requirePattern = try! NSRegularExpression(pattern: #"(?m)^[ \t]*#require[ \t]+(\w+)[^\n]*$"#)

    /// Includes are inlined once each, after the last top-level `attribute`/`varying`/`uniform`/
    /// `struct` before `main` (or the `#if` block holding it), outside any `#if`
    /// (linux-wallpaperengine's rule): WE headers use
    /// the stage's declarations, and shaders with two `main`s wrapped in `#if` get them up front.
    /// A header included inside `#if` blocks keeps their condition, as it would where it stands:
    /// `common_softblending.h` uses `SOFTBLEND_DEPTH_SAMPLER`, which the shader defines only under
    /// `#if SOFTBLENDING`. A header included under different conditions is unconditional.
    static func inlineIncludes(in text: String, path: String,
                               resolve: (String) throws -> String) throws -> String {
        // Dependencies first: a header's own includes are emitted before the header itself, and
        // sibling includes keep their order. An empty condition is unconditional.
        var bodies: [(name: String, body: String)] = []
        var conditions: [String: PreprocessorConditionStack] = [:]
        var children: [String: [String]] = [:]
        func makeUnconditional(_ name: String) {
            conditions[name] = PreprocessorConditionStack()
            children[name, default: []].forEach(makeUnconditional)
        }
        func collect(_ source: String, owner: String?, condition parent: PreprocessorConditionStack) throws -> String {
            var lines = source.components(separatedBy: "\n")
            var stack = PreprocessorConditionStack()
            for index in lines.indices {
                let line = lines[index]
                stack.read(line)
                guard let match = includePattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
                let name = String(line[Range(match.range(at: 1), in: line)!])
                lines[index] = "// (included) #include \"\(name)\""
                let own = stack.nested(in: parent)
                if let stored = conditions[name] {
                    if stored != own { makeUnconditional(name) }
                    continue
                }
                conditions[name] = own
                if let owner { children[owner, default: []].append(name) }
                let body: String
                do { body = try resolve(name) } catch { throw ShaderSourceError.missingInclude(name, in: path) }
                bodies.append((name, try collect(body, owner: name, condition: own)))
            }
            return lines.joined(separator: "\n")
        }
        var main = try collect(text, owner: nil, condition: PreprocessorConditionStack())
        main = dropUnmatchedEndifs(in: commentUnknownRequires(in: main, path: path), path: path)
        guard !bodies.isEmpty else { return main }
        let wrapped = bodies.map { name, body in
            guard let condition = conditions[name], !condition.isEmpty else { return body }
            return "\(condition.opening)\n\(body)\n\(condition.closing)"
        }
        let blob = "\n" + wrapped.joined(separator: "\n") + "\n"
        let insertion = includeInsertionOffset(in: main, testedMacros: testedMacros(in: bodies.map(\.body).joined(separator: "\n")))
        let index = main.utf16.index(main.utf16.startIndex, offsetBy: insertion)
        main.insert(contentsOf: blob, at: index)
        return main
    }

    private static let ifPattern = NSRegularExpression.shader(#"^#\s*if"#)
    private static let endifPattern = NSRegularExpression.shader(#"^#\s*endif\b"#)
    private static let mainPattern = NSRegularExpression.shader(#"\bvoid\s+main\s*\("#)
    /// A function definition's first line: `type name(`, no `;` after the parenthesis.
    private static let functionPattern = NSRegularExpression.shader(#"^[A-Za-z_]\w*\s+[A-Za-z_]\w*\s*\([^;]*$"#)
    private static let declarationPattern = NSRegularExpression.shader(#"^(attribute|varying|uniform|struct)\s"#)

    /// WE's compiler ignores an `#endif` that closes nothing; glslang rejects the whole shader.
    /// Each one dropped is logged (once per shader source read).
    static func dropUnmatchedEndifs(in text: String, path: String = "") -> String {
        var depth = 0
        var lines = text.components(separatedBy: "\n")
        var dropped: [Int] = []
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if ifPattern.matches(trimmed) { depth += 1 }
            if endifPattern.matches(trimmed) {
                if depth == 0 {
                    lines[index] = "// (unmatched) " + lines[index]
                    dropped.append(index + 1)
                } else {
                    depth -= 1
                }
            }
        }
        if !dropped.isEmpty {
            OWELog.debug(.shader, "\(path): unmatched #endif on line(s) \(dropped.map(String.init).joined(separator: ", ")) ignored, as WE's preprocessor does")
        }
        return lines.joined(separator: "\n")
    }

    /// Character offset (UTF-16) where includes go. A macro the headers test (`testedMacros`:
    /// `genericparticle`'s `SHADOW_ATLAS_SAMPLER`, which `common_pbr_2.h` tests with `#ifdef`)
    /// that the shader defines further down, before `main`, moves them past the top-level block
    /// defining it: WE's headers stand where they are included, so they see the definitions
    /// above that point.
    static func includeInsertionOffset(in text: String, testedMacros: Set<String> = []) -> Int {
        let lines = text.components(separatedBy: "\n")
        let mains = lines.filter { mainPattern.matches($0) }.count
        guard mains < 2 else { return 0 }
        var depth = 0
        var offset = 0
        var insertion = 0
        // Braces open at the start of the line, so a multi-line `struct` is passed whole.
        var braces = 0
        var pending = false
        var pendingDefinition = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") { depth += 1 }
            if trimmed.hasPrefix("#endif") { depth = max(0, depth - 1) }
            let lineEnd = offset + line.utf16.count + 1
            // Functions (the shader's own, before `main`) and `PerformLighting_V1` call the headers,
            // so the headers stay ahead of the first of them and of `#require LightingV1`.
            if mainPattern.matches(trimmed) || trimmed.hasPrefix("#require")
                || (braces == 0 && functionPattern.matches(trimmed)) { break }
            if !testedMacros.isEmpty, let name = definedMacro(trimmed), testedMacros.contains(name) {
                pendingDefinition = true
            }
            if pendingDefinition, depth == 0 {
                insertion = max(insertion, lineEnd)
                pendingDefinition = false
            }
            // A declaration inside `#if` counts too, at the end of its top-level block: headers
            // read the shader's conditional uniforms (`fluidsimulation_cursor.h`'s `g_Point0`).
            if braces == 0, declarationPattern.matches(trimmed) {
                pending = true
            }
            braces += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
            if pending, braces <= 0, depth == 0 {
                insertion = lineEnd
                pending = false
            }
            offset = lineEnd
        }
        return min(insertion, text.utf16.count)
    }

    private static let definePattern = NSRegularExpression.shader(#"^#\s*define\s+(\w+)"#)
    private static let testPattern = NSRegularExpression.shader(#"(?m)^[ \t]*#[ \t]*(?:ifdef|ifndef)[ \t]+(\w+)|\bdefined[ \t]*\(?[ \t]*(\w+)"#)

    /// The macro a `#define` line defines; nil for any other line.
    private static func definedMacro(_ line: String) -> String? {
        guard let match = definePattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[range])
    }

    /// The macros `text` tests with `#ifdef`, `#ifndef` or `defined`.
    static func testedMacros(in text: String) -> Set<String> {
        var names = Set<String>()
        for match in testPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            for group in 1...2 {
                if let range = Range(match.range(at: group), in: text) { names.insert(String(text[range])) }
            }
        }
        return names
    }

    /// WE knows one `#require`, `LightingV1`, whose source depends on the variant's combos: it
    /// stays in the text until `expandRequires(in:combos:)`. Any other name is an error in WE's
    /// preprocessor too (0x14016c0ec); it becomes a comment and is logged.
    static func commentUnknownRequires(in text: String, path: String) -> String {
        var result = text
        for match in requirePattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let name = String(text[Range(match.range(at: 1), in: text)!])
            guard name != LightingV1Require.name else { continue }
            OWELog.error(.shader, "\(path): unknown #require \(name); WE generates only \(LightingV1Require.name)")
            result.replaceSubrange(Range(match.range, in: result)!, with: "// (unsupported) #require \(name)")
        }
        return result
    }

    /// `text` with each `#require LightingV1` replaced by WE's generated source for `combos`, which
    /// is empty unless `LIGHTING` is on (docs/lighting-plan.md §2.1), calling the shadow lookups
    /// the inlined headers define.
    static func expandRequires(in text: String, combos: [String: Int]) -> String {
        let matches = requirePattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        let source = LightingV1Require.source(combos: combos, headers: .init(text: text))
        var result = text
        for match in matches.reversed() where text[Range(match.range(at: 1), in: text)!] == LightingV1Require.name {
            result.replaceSubrange(Range(match.range, in: result)!, with: source)
        }
        return result
    }

    // MARK: - Declarations

    private static let comboPattern = try! NSRegularExpression(pattern: #"//\s*\[COMBO\]\s*(\{[^\n]*\})"#)
    private static let uniformPattern = try! NSRegularExpression(
        pattern: #"(?m)^[ \t]*uniform[ \t]+(?:(?:lowp|mediump|highp)[ \t]+)?(\w+)[ \t]+(\w+)[ \t]*(?:\[[ \t]*(\d+)[ \t]*\])?[ \t]*;[ \t]*(?://[ \t]*(\{[^\n]*\}))?"#)

    static func parseCombos(_ text: String) -> [ShaderComboDeclaration] {
        var result: [ShaderComboDeclaration] = []
        for match in comboPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let json = annotation(String(text[Range(match.range(at: 1), in: text)!])),
                  let name = json["combo"] as? String, !result.contains(where: { $0.name == name }) else { continue }
            let value = (json["default"] as? NSNumber)?.intValue ?? Int(json["default"] as? String ?? "") ?? 0
            result.append(ShaderComboDeclaration(name: name.uppercased(), defaultValue: value))
        }
        return result
    }

    static func parseUniforms(_ text: String) -> [ShaderUniformDeclaration] {
        var result: [ShaderUniformDeclaration] = []
        for match in uniformPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let group = { (i: Int) -> String? in Range(match.range(at: i), in: text).map { String(text[$0]) } }
            guard let type = group(1), let name = group(2), !result.contains(where: { $0.name == name }) else { continue }
            result.append(ShaderUniformDeclaration(type: type, name: name, arrayCount: group(3).flatMap(Int.init),
                                                   annotation: group(4).flatMap(annotation) ?? [:]))
        }
        return result
    }

    /// WE annotations are JSON, occasionally with trailing commas or a stray key.
    static func annotation(_ raw: String) -> [String: Any]? {
        if let data = raw.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed]) as? [String: Any] {
            return object
        }
        return nil
    }
}
