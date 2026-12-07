import CBrowsey
import Foundation
import Testing

/// A bzip2 block of a disk image, as `browsey_bunzip2` takes it apart: whole, it gives what went in; damaged, cut
/// short, or longer than the room given, it fails rather than give part of it.
struct BunzipTests {
    /// `data` compressed by the system's bzip2.
    static func compressed(_ data: Data) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bzip2")
        process.arguments = ["-c"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // Written from another thread: bzip2 writes out as it reads, and a full pipe would hold both up.
        let writer = Thread {
            input.fileHandleForWriting.write(data)
            try? input.fileHandleForWriting.close()
        }
        writer.start()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return result
    }

    /// What `source` gives into `room` bytes: the bytes written, or nil when it failed.
    static func bunzip(_ source: Data, room: Int) -> Data? {
        var out = Data(count: room)
        var written = room
        let result = out.withUnsafeMutableBytes { target in
            source.withUnsafeBytes { bytes in
                browsey_bunzip2(bytes.baseAddress, bytes.count, target.baseAddress, &written)
            }
        }
        return result == 0 ? out.prefix(written) : nil
    }

    /// Bytes that compress to something but not to nothing: text with some noise in it.
    static let plain: Data = {
        var data = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 % 251) })
        for index in stride(from: 0, to: data.count, by: 997) { data[index] = UInt8(truncatingIfNeeded: index) }
        return data
    }()

    @Test func aWholeStreamGivesWhatWentIn() throws {
        let packed = try Self.compressed(Self.plain)
        #expect(Self.bunzip(packed, room: Self.plain.count) == Self.plain)
        // More room than it needs: it says how much it wrote.
        #expect(Self.bunzip(packed, room: Self.plain.count + 4096) == Self.plain)
    }

    @Test func moreThanTheRoomGivenFails() throws {
        let packed = try Self.compressed(Self.plain)
        #expect(Self.bunzip(packed, room: Self.plain.count - 1) == nil)
    }

    @Test(arguments: [0.0, 0.1, 0.5, 0.99]) func aStreamCutShortFails(kept: Double) throws {
        let packed = try Self.compressed(Self.plain)
        #expect(Self.bunzip(packed.prefix(Int(Double(packed.count) * kept)), room: Self.plain.count) == nil)
    }

    /// A byte changed in the middle of the data: its checksum no longer matches, or the stream no longer reads.
    @Test func aDamagedStreamFails() throws {
        var packed = try Self.compressed(Self.plain)
        packed[packed.count / 2] ^= 0x5A
        #expect(Self.bunzip(packed, room: Self.plain.count) == nil)
    }

    @Test func bytesThatAreNoBzip2Fail() {
        let noise = Data((0..<4096).map { _ in UInt8.random(in: 0...255) })
        #expect(Self.bunzip(noise, room: 1 << 20) == nil)
        // A bzip2 header and nothing after it.
        #expect(Self.bunzip(Data("BZh9".utf8), room: 1 << 20) == nil)
    }
}
