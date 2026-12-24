// Liest den Text aus Bildschirmfotos (macOS, Vision). Aufruf: swift ocr.swift bild.png ...
import Foundation
import Vision

for path in CommandLine.arguments.dropFirst() {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    do {
        try VNImageRequestHandler(url: URL(fileURLWithPath: path)).perform([request])
        print("=== \(path)")
        for line in request.results ?? [] { print(line.topCandidates(1).first?.string ?? "") }
    } catch {
        FileHandle.standardError.write("\(path): \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}
