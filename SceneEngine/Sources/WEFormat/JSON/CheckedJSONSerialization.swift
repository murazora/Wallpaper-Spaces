import Foundation

/// The one way to write a Foundation object as JSON. `JSONSerialization.data(withJSONObject:)`
/// raises an Objective-C exception, which Swift's `do`/`catch` and `try?` can't catch, for a NaN or
/// infinite number, a value of a type JSON has no spelling for, a non-string key, or a scalar at
/// the top without `.fragmentsAllowed`; the process then stops. This checks first and throws.
public enum CheckedJSONSerialization {
    public struct InvalidValue: Error, CustomStringConvertible, Equatable {
        /// Where the value is, as a key path from the top (`$`, `$.timeline.duration`, `$[2]`).
        public let path: String
        public let reason: String

        public var description: String { "\(path): \(reason)" }
    }

    /// `object` as JSON, or `InvalidValue` for the first value JSON can't carry.
    public static func data(withJSONObject object: Any, options: JSONSerialization.WritingOptions = []) throws -> Data {
        if let invalid = firstInvalidValue(in: object, allowsFragments: options.contains(.fragmentsAllowed)) {
            throw invalid
        }
        return try JSONSerialization.data(withJSONObject: object, options: options)
    }

    /// The first value `JSONSerialization` would raise on, or nil when `object` writes.
    public static func firstInvalidValue(in object: Any, allowsFragments: Bool = false) -> InvalidValue? {
        if !allowsFragments, !(object is [Any]), !(object is [AnyHashable: Any]), !(object is NSArray),
           !(object is NSDictionary) {
            return InvalidValue(path: "$", reason: "a \(type(of: object)) at the top needs .fragmentsAllowed")
        }
        return check(object, path: "$")
    }

    private static func check(_ value: Any, path: String) -> InvalidValue? {
        switch value {
        case is String, is NSString, is NSNull:
            return nil
        case let number as NSNumber:
            // A Bool is an NSNumber too, and always finite.
            let double = number.doubleValue
            return double.isFinite ? nil : InvalidValue(path: path, reason: "\(double) has no JSON spelling")
        case let array as [Any]:
            for (index, element) in array.enumerated() {
                if let invalid = check(element, path: "\(path)[\(index)]") { return invalid }
            }
            return nil
        case let dictionary as [AnyHashable: Any]:
            for (key, element) in dictionary {
                guard let name = key.base as? String else {
                    return InvalidValue(path: path, reason: "the key \(key) isn't a string")
                }
                if let invalid = check(element, path: "\(path).\(name)") { return invalid }
            }
            return nil
        default:
            // A nil Optional inside an `Any` bridges to NSNull; a non-nil one was unwrapped above.
            if Mirror(reflecting: value).displayStyle == .optional { return nil }
            return InvalidValue(path: path, reason: "a \(type(of: value)) has no JSON spelling")
        }
    }
}
