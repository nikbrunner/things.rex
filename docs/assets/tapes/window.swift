// window list                       the windows of Rex, as JSON lines
// window film <id> <file> <stop>   films one window into ProRes 4444 until the file <stop> exists
import AVFoundation
import AppKit
import ScreenCaptureKit

final class Film: NSObject, SCStreamOutput, SCStreamDelegate {
  let writer: AVAssetWriter, input: AVAssetWriterInput
  var frames = 0, dropped = 0

  init(_ path: String, _ width: Int, _ height: Int) throws {
    writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: path), fileType: .mov)
    input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.proRes4444, AVVideoWidthKey: width, AVVideoHeightKey: height,
    ])
    input.expectsMediaDataInRealTime = true
    writer.add(input)
    writer.startWriting()
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    print("stopped: \(error)")
    exit(1)
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
    let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
    guard info?.first?[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
    if frames == 0 {
      writer.startSession(atSourceTime: buffer.presentationTimeStamp)
      print("recording")
      fflush(stdout)
    }
    if input.isReadyForMoreMediaData && input.append(buffer) { frames += 1 } else { dropped += 1 }
  }
}

// ScreenCaptureKit needs a connection to the window server.
_ = NSApplication.shared
let args = CommandLine.arguments
if args[1] == "list" {
  let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
  for w in windows where w["kCGWindowOwnerName"] as? String == "Rex" && w["kCGWindowLayer"] as? Int == 0 {
    let line: [String: Any] = ["id": w["kCGWindowNumber"]!, "name": w["kCGWindowName"] ?? "", "bounds": w["kCGWindowBounds"]!]
    print(String(data: try JSONSerialization.data(withJSONObject: line), encoding: .utf8)!)
  }
  exit(0)
}

let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
guard let window = content.windows.first(where: { $0.windowID == UInt32(args[2])! }) else {
  print("no window \(args[2])")
  exit(1)
}
let config = SCStreamConfiguration()
config.width = Int(window.frame.width) * 2
config.height = Int(window.frame.height) * 2
config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
config.pixelFormat = kCVPixelFormatType_32BGRA
config.colorSpaceName = CGColorSpace.sRGB
config.showsCursor = false
config.ignoreShadowsSingleWindow = true
// The search bar of Rex is one.
config.includeChildWindows = true
config.queueDepth = 8
let film = try Film(args[3], config.width, config.height)
let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: film)
let queue = DispatchQueue(label: "film")
try stream.addStreamOutput(film, type: .screen, sampleHandlerQueue: queue)
try await stream.startCapture()
// A story that hangs must not fill the disk.
let deadline = Date.now + 60
while !FileManager.default.fileExists(atPath: args[4]) && Date.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
try await stream.stopCapture()
queue.sync { film.input.markAsFinished() }
film.writer.endSession(atSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
await film.writer.finishWriting()
print("\(film.frames) frames, \(film.dropped) dropped")
exit(film.writer.error == nil && film.dropped == 0 ? 0 : 1)
