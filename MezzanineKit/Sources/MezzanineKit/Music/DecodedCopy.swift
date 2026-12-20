import AudioToolbox
import AVFoundation
import Foundation

public enum DecodedCopyError: Error, Sendable, Equatable {
    case cannotOpen(OSStatus)
    case unreadable(OSStatus)
    case empty
}

/// A whole audio file decoded in order into a float CAF, for codecs `AVAudioFile` decodes
/// exactly from the start but seeks inexactly (Vorbis, `MusicRoute.needsDecodedCopy`). The copy
/// is 32-bit float so peaks above full scale survive (decoded Vorbis often reaches 1.2).
///
/// Reads through `ExtAudioFile`: `AVAudioFile.read` throws away the last read when it runs past
/// the file's real end (a Vorbis file can declare more frames than it holds), and an
/// `AVAudioFile` writer must be closed before the copy is whole.
public enum DecodedCopy {
    /// Decodes `source` into a CAF at `destination` (replaced if there). Returns the frame count.
    @discardableResult
    public static func write(from source: URL, to destination: URL) throws -> Int64 {
        var opened: ExtAudioFileRef?
        let status = ExtAudioFileOpenURL(source as CFURL, &opened)
        guard status == noErr, let input = opened else { throw DecodedCopyError.cannotOpen(status) }
        defer { ExtAudioFileDispose(input) }

        var fileFormat = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let formatStatus = ExtAudioFileGetProperty(input, kExtAudioFileProperty_FileDataFormat, &size, &fileFormat)
        guard formatStatus == noErr, fileFormat.mSampleRate > 0, fileFormat.mChannelsPerFrame > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: fileFormat.mSampleRate,
                                         channels: fileFormat.mChannelsPerFrame) else {
            throw DecodedCopyError.cannotOpen(formatStatus)
        }
        var client = format.streamDescription.pointee
        let clientStatus = ExtAudioFileSetProperty(input, kExtAudioFileProperty_ClientDataFormat,
                                                   UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        guard clientStatus == noErr else { throw DecodedCopyError.cannotOpen(clientStatus) }

        try? FileManager.default.removeItem(at: destination)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = try AVAudioFile(forWriting: destination, settings: settings,
                                     commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { throw DecodedCopyError.empty }
        var total: Int64 = 0
        do {
            while true {
                try Task.checkCancellation()
                var frames = UInt32(chunk)
                buffer.frameLength = chunk
                let read = ExtAudioFileRead(input, &frames, buffer.mutableAudioBufferList)
                if frames > 0 {
                    buffer.frameLength = frames
                    try output.write(from: buffer)
                    total += Int64(frames)
                }
                // An error after the last whole frames is the end of what the file holds.
                if read != noErr {
                    if total == 0 { throw DecodedCopyError.unreadable(read) }
                    break
                }
                if frames == 0 { break }
            }
            output.close()
        } catch {
            output.close()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        guard total > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw DecodedCopyError.empty
        }
        return total
    }
}
