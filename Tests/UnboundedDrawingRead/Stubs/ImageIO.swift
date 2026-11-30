import Foundation

public typealias CFData = Data

public enum CGInterpolationQuality {
    case `default`, none, low, medium, high
}

public class CGContext {
    public var interpolationQuality: CGInterpolationQuality = .default
    public func draw(_ image: CGImage, in rect: CGRect) {}
}

public class CGImage {
    public var width: Int { 0 }
    public var height: Int { 0 }
}

public class CGImageSource {}

public class CFDictionary {}

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? { nil }

public func CGImageSourceCreateImageAtIndex(_ source: CGImageSource, _ index: Int, _ options: CFDictionary?) -> CGImage? { nil }
