// Stress ImageIO / RawCamera with concurrent reads of RAW files.
// usage: rawstress <op> <same|pairs|spread> <threads> <seconds> <listfile> [shouldCache 0|1]
// ops: meta (CopyMetadataAtIndex), props (CopyPropertiesAtIndex), count (GetCount only),
//      embthumb (own embedded thumbnail, no decode), decthumb (thumbnail decoded from sensor data, 512px),
//      image (CreateImageAtIndex + force pixels), cifilter (CIRAWFilter render 512px),
//      mixed (a random op per call), mixedlight (a random light op per call)
import CoreImage
import Foundation
import ImageIO

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
guard args.count >= 6 else {
    print("usage: rawstress <op> <same|spread|pairs> <threads> <seconds> <listfile> [shouldCache]")
    exit(2)
}
let op = args[1]
let fileMode = args[2]
let threads = Int(args[3])!
let seconds = Double(args[4])!
let files = try! String(contentsOfFile: args[5], encoding: .utf8).split(separator: "\n").map(String.init)
let shouldCache = args.count > 6 && args[6] == "1"
precondition(!files.isEmpty)

let ciContext = CIContext(options: [.cacheIntermediates: false])

func run(_ op: String, _ path: String) -> Bool {
    let url = URL(fileURLWithPath: path) as CFURL
    let opts = [kCGImageSourceShouldCache: shouldCache] as CFDictionary
    switch op {
    case "cifilter":
        guard let filter = CIRAWFilter(imageURL: URL(fileURLWithPath: path)) else { return false }
        filter.scaleFactor = 0.1
        guard let out = filter.outputImage else { return false }
        return ciContext.createCGImage(out, from: out.extent) != nil
    default: break
    }
    guard let source = CGImageSourceCreateWithURL(url, opts) else { return false }
    switch op {
    case "count":
        return CGImageSourceGetCount(source) > 0
    case "meta":
        return CGImageSourceCopyMetadataAtIndex(source, 0, nil) != nil
    case "props":
        return CGImageSourceCopyPropertiesAtIndex(source, 0, opts) != nil
    case "embthumb":
        let o: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false, kCGImageSourceCreateThumbnailFromImageAlways: false,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, o as CFDictionary) != nil
    case "decthumb":
        let o: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, o as CFDictionary) != nil
    case "image":
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, opts) else { return false }
        return image.dataProvider?.data != nil
    default:
        fatalError("unknown op \(op)")
    }
}

let lightOps = ["meta", "props", "count", "embthumb"]
let allOps = ["meta", "props", "count", "embthumb", "decthumb", "cifilter"]
let counter = NSLock()
var calls = 0
var failures = 0
let deadline = Date().addingTimeInterval(seconds)
let group = DispatchGroup()
let start = Date()
for t in 0..<threads {
    group.enter()
    Thread.detachNewThread {
        var i = t
        var local = 0
        var bad = 0
        while Date() < deadline {
            let path: String
            switch fileMode {
            case "same": path = files[0]
            case "pairs": path = files[(i / 2) % files.count]  // threads collide on the same file in pairs
            default: path = files[i % files.count]
            }
            let thisOp = op == "mixed" ? allOps.randomElement()! : op == "mixedlight" ? lightOps.randomElement()! : op
            let ok = autoreleasepool { run(thisOp, path) }
            if !ok { bad += 1 }
            local += 1
            i += threads
        }
        counter.lock()
        calls += local
        failures += bad
        counter.unlock()
        group.leave()
    }
}
group.wait()
print(
    "OK op=\(op) mode=\(fileMode) threads=\(threads) cache=\(shouldCache) calls=\(calls) failures=\(failures) secs=\(String(format: "%.1f", Date().timeIntervalSince(start)))"
)
