import Foundation

/// The `#if` blocks enclosing a line of shader source, read line by line. Each open block is kept
/// as its own directives up to the branch the line is in (`#if A` / `#elif B` / `#else`), so
/// wrapping text in `opening` … `closing` selects it exactly as the original blocks did, with the
/// preprocessor's own reading of every condition (an undefined name, `defined`, comments).
struct PreprocessorConditionStack: Equatable {
    /// Per open block: its directives, from `#if…` to the current branch's.
    private(set) var frames: [[String]] = []

    var isEmpty: Bool { frames.isEmpty }

    /// The directives that open the blocks, with earlier branches left empty.
    var opening: String { frames.map { $0.joined(separator: "\n") }.joined(separator: "\n") }

    /// One `#endif` per block.
    var closing: String { Array(repeating: "#endif", count: frames.count).joined(separator: "\n") }

    /// These blocks inside `outer`'s.
    func nested(in outer: PreprocessorConditionStack) -> PreprocessorConditionStack {
        var result = outer
        result.frames += frames
        return result
    }

    mutating func read(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return }
        let keyword = trimmed.dropFirst().trimmingCharacters(in: .whitespaces).prefix { $0.isLetter }
        switch keyword {
        case "if", "ifdef", "ifndef": frames.append([trimmed])
        case "elif", "else":
            guard !frames.isEmpty else { return }
            frames[frames.count - 1].append(trimmed)
        case "endif": _ = frames.popLast()
        default: return
        }
    }
}
