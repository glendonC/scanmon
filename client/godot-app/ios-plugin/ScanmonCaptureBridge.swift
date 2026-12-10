import ARKit
import AVFoundation
import CoreGraphics
import CoreHaptics
import CoreImage
import CoreLocation
import Foundation
import ImageIO
import SensitiveContentAnalysis
import UniformTypeIdentifiers
import Vision

// Scanmon iOS Capture, Privacy Gate & Haptics Native Bridge (Swift 6, iOS 26 SDK)
//
// Strict / / & P0-7 Invariants:
//  1. Single camera ownership: ARSession runs EXCLUSIVELY on LiDAR-capable iPhones
//     (delivering both RGB capturedImage and LiDAR sceneDepth). AVCaptureSession runs
// ONLY as a mutually exclusive fallback on non-LiDAR devices - never simultaneously.
//  2. Immediate camera teardown: `arSession.pause()` / `captureSession.stopRunning()`
//     (on dedicated serial `cameraQueue`) fires immediately upon shutter capture to
//     prevent thermal throttling, battery drain, and main-thread stalls.
//  3. Off-@MainActor execution: camera session lifecycle runs on a dedicated serial
//     DispatchQueue (`cameraQueue`), and all Vision / SensitiveContentAnalysis /
//     CoreImage / JPEG sanitization executes on `Task.detached` so the 60 FPS Godot
//     Metal render thread never blocks.
//  4. Full on-device privacy & physicality gate BEFORE any byte leaves the device:
//     - Driving / speed lock (> 15 km/h = > 4.17 m/s via CLLocationManager)
//     - Upright portrait orientation (`.oriented(.right)` for portrait back camera)
//     - VNDetectFaceRectanglesRequest + VNDetectHumanRectanglesRequest +
//       VNRecognizeAnimalsRequest + VNRecognizeTextRequest (PII regexes: Luhn-verified
//       13-19 digit credit cards, SSNs, passport MRZ / driver's licenses, US plates,
//       plus > 4 text block cap)
//     - Apple SensitiveContentAnalysis (`SCSensitivityAnalyzer.analyzeImage(_:)`)
//     - Multi-signal anti-screen recapture check (LiDAR plane-fit depth std dev < 6 mm
//       AND RGB chromatic/Moiré/high-luminance emissive grid variance)
//     - `VNGenerateForegroundInstanceMaskRequest` isolating primary foreground object
//       composited strictly onto exact `#808080` (RGB 128, 128, 128) neutral matte
//     - EXIF/GPS/TIFF-stripped 784x784 sRGB JPEG strictly <= 262,144 bytes
//  5. CoreHaptics tactile feedback. ZERO usage or import of FoundationModels.

public enum ScanmonCaptureError: Error, Sendable, Equatable {
    case cameraBusy
    case noFrameAvailable
    case privacyGateRejected(reason: String)
    case encodingFailed
    case payloadExceededCap(bytes: Int)
}

public enum ScanmonHapticKind: String, Sendable {
    case light
    case medium
    case heavy
    case pet
    case electricChain = "electric_chain"
    case hydrantRupture = "hydrant_rupture"
}

public struct SanitizedCapturePayload: Sendable {
    public let jpegData: Data
    public let width: Int
    public let height: Int
    public let estimatedScaleCm: Float?
    public let sensorDepthAvailable: Bool
    public let exifStripped: Bool
    public let foregroundMatteHex: String
}

public struct ScreenRecaptureAssessment: Sendable, Equatable {
    public let depthPlanarStdDevMm: Float?
    public let isDepthPlanar: Bool
    public let rgbMoireScore: Float
    public let rgbEmissiveScore: Float
    public let chromaticVariance: Float
    public let isRGBScreenLike: Bool
    public let isScreenRecapture: Bool
}

public struct PrivacyGateResult: Sendable {
    public let approved: Bool
    public let rejectionReason: String?
    public let detectedFaces: Int
    public let detectedHumans: Int
    public let detectedAnimals: Int
    public let detectedTextBlocks: Int
    public let detectedPIICategory: String?
    public let sensitiveContentFlagged: Bool
    public let sensitivityPolicyActive: Bool
    public let screenRecapture: ScreenRecaptureAssessment?
}

/// Immutable wrapper transferring read-only CVPixelBuffer ownership across Swift 6 task hops.
private final class SendablePixelBufferBox: @unchecked Sendable {
    let buffer: CVPixelBuffer

    init(_ buffer: CVPixelBuffer) {
        self.buffer = buffer
    }
}

/// Thread-safe CLLocationManager speed monitor enforcing the > 15 km/h (> 4.17 m/s) driving lock.
public final class ScanmonSpeedMonitor: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    public static let drivingSpeedLockMetersPerSecond: Double = 4.17 // 15.0 km/h ≈ 4.17 m/s

    private let lock = NSLock()
    private var manager: CLLocationManager?
    private var _latestSpeedMps: Double = 0.0
    private var _latestTimestamp: Date = .distantPast
    private var _overrideSpeedMps: Double?

    public override init() {
        super.init()
    }

    public var currentSpeedMetersPerSecond: Double {
        lock.lock()
        defer { lock.unlock() }
        if let overrideSpeed = _overrideSpeedMps {
            return max(0.0, overrideSpeed)
        }
        if Date().timeIntervalSince(_latestTimestamp) > 15.0 {
            return 0.0
        }
        return max(0.0, _latestSpeedMps)
    }

    public var isDrivingSpeedLockActive: Bool {
        currentSpeedMetersPerSecond > Self.drivingSpeedLockMetersPerSecond
    }

    public func setOverrideSpeedMetersPerSecond(_ speedMps: Double?) {
        lock.lock()
        _overrideSpeedMps = speedMps
        lock.unlock()
    }

    public func startMonitoringIfAuthorized() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let mgr: CLLocationManager
            self.lock.lock()
            if let existing = self.manager {
                mgr = existing
            } else {
                let created = CLLocationManager()
                created.desiredAccuracy = kCLLocationAccuracyBest
                created.distanceFilter = 5.0
                created.delegate = self
                self.manager = created
                mgr = created
            }
            self.lock.unlock()

            let status = mgr.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                mgr.startUpdatingLocation()
                if let loc = mgr.location, loc.speed >= 0.0 {
                    self.recordLocationSpeed(loc.speed, timestamp: loc.timestamp)
                }
            }
        }
    }

    public func stopMonitoring() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let mgr = self.manager
            self.lock.unlock()
            mgr?.stopUpdatingLocation()
        }
    }

    private func recordLocationSpeed(_ speed: CLLocationSpeed, timestamp: Date) {
        guard speed >= 0.0 else { return }
        lock.lock()
        _latestSpeedMps = speed
        _latestTimestamp = timestamp
        lock.unlock()
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.speed >= 0.0 else { return }
        recordLocationSpeed(latest.speed, timestamp: latest.timestamp)
    }
}

/// Pure on-device Apple Vision + SensitiveContentAnalysis safety filter, multi-signal
/// anti-screen check, foreground `#808080` matte isolation, and 784x784 EXIF-free JPEG sanitizer.
public struct ScanmonFrameSanitizer: Sendable {
    public static let targetDimension: Int = 784
    public static let maxUploadBytes: Int = 262_144
    public static let maxAllowedTextBlocks: Int = 4
    public static let neutralMatteByte: UInt8 = 128
    public static let neutralMatteHex: String = "#808080"
    public static let maxPlanarScreenStdDevMm: Float = 6.0

    public init() {}

    /// Orients raw camera CVPixelBuffer to upright portrait CGImage (default `.right` for iPhone back camera).
    public func createUprightCGImage(
        from pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .right
    ) throws -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ciContext = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: colorSpace,
            .outputColorSpace: colorSpace,
        ])
        let orientedCI = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = orientedCI.extent.integral
        guard !extent.isEmpty,
              let cgImage = ciContext.createCGImage(orientedCI, from: extent) else {
            throw ScanmonCaptureError.encodingFailed
        }
        return cgImage
    }

    /// Real Luhn checksum validation for 13–19 digit payment card PAN candidates.
    public static func isValidLuhn(_ rawDigits: String) -> Bool {
        let digits = rawDigits.compactMap { $0.wholeNumberValue }
        guard digits.count >= 13, digits.count <= 19 else { return false }
        if Set(digits).count <= 1 { return false }

        var sum = 0
        for (idx, digit) in digits.reversed().enumerated() {
            if idx % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? (doubled - 9) : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }

    /// Active PII regex OCR detector catching payment cards (Luhn), SSNs, passport MRZ /
    /// driver's licenses, and US license plates even inside 1–2 recognized text blocks.
    public static func detectPII(inStrings strings: [String]) -> String? {
        guard !strings.isEmpty else { return nil }
        let joined = strings.joined(separator: "\n")
        let upperJoined = joined.uppercased()

        // 1. Credit / Debit card digit sequences (13–19 digits with real Luhn verification)
        if let cardRegex = try? NSRegularExpression(pattern: #"(?<!\d)(?:\d[ \-]*){12,18}\d(?!\d)"#) {
            let candidates = strings + [joined]
            for text in candidates {
                let nsText = text as NSString
                let matches = cardRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
                for match in matches {
                    let raw = nsText.substring(with: match.range)
                    let digitsOnly = raw.filter { $0.isASCII && $0.isNumber }
                    if digitsOnly.count >= 13, digitsOnly.count <= 19, isValidLuhn(digitsOnly) {
                        return "pii_credit_card_detected"
                    }
                }
            }
        }

        // 2. US Social Security Number patterns (\b\d{3}-\d{2}-\d{4}\b)
        if matchesPattern(#"\b\d{3}-\d{2}-\d{4}\b"#, in: joined) {
            return "pii_ssn_detected"
        }

        // 3. Passport MRZ lines (P<[A-Z]{3}, ID<[A-Z]{3}, V<[A-Z]{3}) & Driver's License / Gov IDs
        if matchesPattern(#"P<[A-Z]{3}[A-Z0-9<]{3,}"#, in: upperJoined)
            || matchesPattern(#"(?:ID|I<|V<|A<|C<)[A-Z]{2,3}[A-Z0-9<]{4,}"#, in: upperJoined)
            || matchesPattern(#"[A-Z0-9]{2,}<<[A-Z0-9<]{3,}"#, in: upperJoined)
        {
            return "pii_passport_mrz_detected"
        }

        let hasGovIDKeyword = matchesPattern(
            #"\b(DRIVER'?S?\s*LICEN[CS]E|IDENTIFICATION\s*CARD|PASSPORT\s*(NO|NUMBER)?|DLN?|LIC\.?\s*NO\.?)\b"#,
            in: upperJoined
        )
        if hasGovIDKeyword && matchesPattern(#"\b[A-Z0-9][A-Z0-9\-]{6,14}\b"#, in: upperJoined) {
            return "pii_drivers_license_detected"
        }
        for block in strings {
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            // Standalone state DL format such as A12345678 / D123-456-78-901-0
            if matchesPattern(#"^[A-Z]\d{7,12}$"#, in: trimmed)
                || matchesPattern(#"^[A-Z]\d{3}-\d{3}-\d{2}-\d{3}-\d$"#, in: trimmed)
            {
                return "pii_drivers_license_detected"
            }
        }

        // 4. US License Plate patterns (catches 1–2 block standalone plates)
        let platePatterns = [
            #"\b[A-Z]{3}[ \-]\d{4}\b"#,
            #"\b[A-Z]{3}\d{4}\b"#,
            #"\b[A-Z]{3}[ \-]\d{3}\b"#,
            #"\b\d[A-Z]{3}\d{3}\b"#,
            #"\b\d{3}[ \-][A-Z]{3}\b"#,
            #"\b[A-Z]\d{2}[ \-][A-Z]{3}\b"#,
            #"\b[A-Z]{2}[ \-]\d{4,5}\b"#,
        ]
        for block in strings {
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard trimmed.count >= 6, trimmed.count <= 12 else { continue }
            for pattern in platePatterns {
                if matchesPattern(pattern, in: trimmed) {
                    return "pii_license_plate_detected"
                }
            }
        }

        return nil
    }

    private static func matchesPattern(_ pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, range: range) != nil
    }

    /// Evaluates Apple on-device SensitiveContentAnalysis (`SCSensitivityAnalyzer.analyzeImage(_:)`).
    public func evaluateSensitiveContent(cgImage: CGImage) async throws -> (isSensitive: Bool, policyActive: Bool) {
        let analyzer = SCSensitivityAnalyzer()
        let policy = analyzer.analysisPolicy
        do {
            let analysis = try await analyzer.analyzeImage(cgImage)
            return (analysis.isSensitive, policy != .disabled)
        } catch {
            if policy == .disabled {
                // Device Settings has Sensitive Content Warning / Communication Safety disabled.
                return (false, false)
            }
            // Fail closed if policy is active and analysis errored unexpectedly.
            throw ScanmonCaptureError.privacyGateRejected(reason: "sensitive_content_analysis_failed")
        }
    }

    /// Multi-signal anti-screen recapture detector:
    /// Rejects ONLY when BOTH LiDAR plane-fit depth variance (< 6 mm std dev) AND
    /// RGB chromatic/Moiré/high-luminance emissive grid variance signal a screen recapture.
    public func evaluateAntiScreenRecapture(
        uprightCGImage: CGImage,
        depthMap: CVPixelBuffer?
    ) -> ScreenRecaptureAssessment {
        let depthStdDevMm = depthMap.flatMap { computeCentralDepthPlaneStdDevMm(depthMap: $0) }
        let isDepthPlanar = depthStdDevMm.map { $0 < Self.maxPlanarScreenStdDevMm } ?? false

        let rgbSignals = computeRGBScreenSignals(cgImage: uprightCGImage)
        let isRGBScreenLike =
            (rgbSignals.moireScore >= 0.24 && rgbSignals.emissiveScore >= 0.30)
            || (rgbSignals.moireScore >= 0.36 && rgbSignals.chromaticVariance >= 0.018)

        return ScreenRecaptureAssessment(
            depthPlanarStdDevMm: depthStdDevMm,
            isDepthPlanar: isDepthPlanar,
            rgbMoireScore: rgbSignals.moireScore,
            rgbEmissiveScore: rgbSignals.emissiveScore,
            chromaticVariance: rgbSignals.chromaticVariance,
            isRGBScreenLike: isRGBScreenLike,
            isScreenRecapture: isDepthPlanar && isRGBScreenLike
        )
    }

    /// Fits a best-fit 3D plane z = a*u + b*v + c across the central subject patch of LiDAR
    /// sceneDepth and returns the residual standard deviation in millimeters.
    public func computeCentralDepthPlaneStdDevMm(depthMap: CVPixelBuffer) -> Float? {
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        guard width >= 8, height >= 8, let baseAddr = CVPixelBufferGetBaseAddress(depthMap) else {
            return nil
        }

        let floatPtr = baseAddr.assumingMemoryBound(to: Float32.self)
        let rowFloats = CVPixelBufferGetBytesPerRow(depthMap) / MemoryLayout<Float32>.stride

        let xStart = Int(Float(width) * 0.32)
        let xEnd = Int(Float(width) * 0.68)
        let yStart = Int(Float(height) * 0.32)
        let yEnd = Int(Float(height) * 0.68)
        let stepX = max(1, (xEnd - xStart) / 14)
        let stepY = max(1, (yEnd - yStart) / 14)

        var samples: [(u: Double, v: Double, z: Double)] = []
        samples.reserveCapacity(225)

        var y = yStart
        while y <= yEnd {
            let vNorm = (Double(y) / Double(max(1, height - 1))) * 2.0 - 1.0
            var x = xStart
            while x <= xEnd {
                let z = Double(floatPtr[y * rowFloats + x])
                if z.isFinite && z > 0.12 && z < 4.5 {
                    let uNorm = (Double(x) / Double(max(1, width - 1))) * 2.0 - 1.0
                    samples.append((uNorm, vNorm, z))
                }
                x += stepX
            }
            y += stepY
        }

        guard samples.count >= 25 else { return nil }

        // Normal equations for plane z = a*u + b*v + c
        var sUU = 0.0, sUV = 0.0, sU = 0.0
        var sVV = 0.0, sV = 0.0
        var sUZ = 0.0, sVZ = 0.0, sZ = 0.0
        let n = Double(samples.count)

        for s in samples {
            sUU += s.u * s.u
            sUV += s.u * s.v
            sU += s.u
            sVV += s.v * s.v
            sV += s.v
            sUZ += s.u * s.z
            sVZ += s.v * s.z
            sZ += s.z
        }

        guard let plane = solve3x3(
            a00: sUU, a01: sUV, a02: sU, b0: sUZ,
            a10: sUV, a11: sVV, a12: sV, b1: sVZ,
            a20: sU,  a21: sV,  a22: n,  b2: sZ
        ) else {
            return nil
        }

        var sumSqResidual = 0.0
        for s in samples {
            let pred = plane.a * s.u + plane.b * s.v + plane.c
            let err = s.z - pred
            sumSqResidual += err * err
        }
        let stdDevMeters = sqrt(sumSqResidual / n)
        return Float(stdDevMeters * 1000.0)
    }

    private func solve3x3(
        a00: Double, a01: Double, a02: Double, b0: Double,
        a10: Double, a11: Double, a12: Double, b1: Double,
        a20: Double, a21: Double, a22: Double, b2: Double
    ) -> (a: Double, b: Double, c: Double)? {
        let det =
            a00 * (a11 * a22 - a12 * a21)
            - a01 * (a10 * a22 - a12 * a20)
            + a02 * (a10 * a21 - a11 * a20)
        guard abs(det) > 1e-12 else { return nil }

        let detA =
            b0 * (a11 * a22 - a12 * a21)
            - a01 * (b1 * a22 - a12 * b2)
            + a02 * (b1 * a21 - a11 * b2)
        let detB =
            a00 * (b1 * a22 - a12 * b2)
            - b0 * (a10 * a22 - a12 * a20)
            + a02 * (a10 * b2 - b1 * a20)
        let detC =
            a00 * (a11 * b2 - b1 * a21)
            - a01 * (a10 * b2 - b1 * a20)
            + b0 * (a10 * a21 - a11 * a20)

        return (detA / det, detB / det, detC / det)
    }

    private func computeRGBScreenSignals(
        cgImage: CGImage
    ) -> (moireScore: Float, emissiveScore: Float, chromaticVariance: Float) {
        let gridSize = 128
        let cropW = max(16, cgImage.width / 2)
        let cropH = max(16, cgImage.height / 2)
        let cropRect = CGRect(
            x: (cgImage.width - cropW) / 2,
            y: (cgImage.height - cropH) / 2,
            width: cropW,
            height: cropH
        )
        guard let centerCG = cgImage.cropping(to: cropRect) else {
            return (0.0, 0.0, 0.0)
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: gridSize * gridSize * 4)
        let drawn: Bool = rgba.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: gridSize,
                      height: gridSize,
                      bitsPerComponent: 8,
                      bytesPerRow: gridSize * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .none
            ctx.draw(centerCG, in: CGRect(x: 0, y: 0, width: gridSize, height: gridSize))
            return true
        }
        guard drawn else { return (0.0, 0.0, 0.0) }

        var hfEnergy = 0.0
        var totalEnergy = 0.0
        var chromaticSqSum = 0.0
        var emissiveCount = 0
        var sampleCount = 0

        let inv255 = 1.0 / 255.0
        for y in 1..<(gridSize - 1) {
            for x in 1..<(gridSize - 1) {
                let idx = (y * gridSize + x) * 4
                let r = Double(rgba[idx]) * inv255
                let g = Double(rgba[idx + 1]) * inv255
                let b = Double(rgba[idx + 2]) * inv255

                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let maxCh = max(r, max(g, b))
                let minCh = min(r, min(g, b))
                if luma > 0.78 || (maxCh > 0.88 && (maxCh - minCh) > 0.12) {
                    emissiveCount += 1
                }

                let idxL = idx - 4
                let idxR = idx + 4
                let idxU = idx - gridSize * 4
                let idxD = idx + gridSize * 4

                let lapR = abs(4.0 * r - (Double(rgba[idxL]) + Double(rgba[idxR]) + Double(rgba[idxU]) + Double(rgba[idxD])) * inv255)
                let lapG = abs(4.0 * g - (Double(rgba[idxL + 1]) + Double(rgba[idxR + 1]) + Double(rgba[idxU + 1]) + Double(rgba[idxD + 1])) * inv255)
                let lapB = abs(4.0 * b - (Double(rgba[idxL + 2]) + Double(rgba[idxR + 2]) + Double(rgba[idxU + 2]) + Double(rgba[idxD + 2])) * inv255)

                let meanLap = (lapR + lapG + lapB) / 3.0
                hfEnergy += meanLap
                totalEnergy += (luma + 0.05)

                let subpixelDispersion = abs(lapR - lapG) + abs(lapG - lapB)
                chromaticSqSum += subpixelDispersion * subpixelDispersion
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else { return (0.0, 0.0, 0.0) }
        let moireScore = Float(min(1.0, hfEnergy / max(1e-6, totalEnergy)))
        let emissiveScore = Float(Double(emissiveCount) / Double(sampleCount))
        let chromaticVar = Float(chromaticSqSum / Double(sampleCount))
        return (moireScore, emissiveScore, chromaticVar)
    }

    /// Runs the complete on-device Apple Vision + PII Regex + SensitiveContentAnalysis +
    /// Multi-Signal Anti-Screen gate strictly on the upright portrait frame.
    public func evaluatePrivacyGate(
        uprightCGImage: CGImage,
        depthMap: CVPixelBuffer? = nil
    ) async throws -> PrivacyGateResult {
        let faceReq = VNDetectFaceRectanglesRequest()
        let humanReq = VNDetectHumanRectanglesRequest()
        humanReq.upperBodyOnly = false
        let animalReq = VNRecognizeAnimalsRequest()
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLevel = .accurate
        textReq.usesLanguageCorrection = false

        let handler = VNImageRequestHandler(cgImage: uprightCGImage, orientation: .up, options: [:])
        try handler.perform([faceReq, humanReq, animalReq, textReq])

        let faceCount = faceReq.results?.count ?? 0
        let humanCount = humanReq.results?.count ?? 0
        let animalCount = animalReq.results?.count ?? 0

        var recognizedStrings: [String] = []
        var significantTextBlocks = 0
        for obs in textReq.results ?? [] {
            let candidates = obs.topCandidates(2)
            if let top = candidates.first {
                let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count >= 4 {
                    significantTextBlocks += 1
                }
            }
            for cand in candidates {
                let trimmed = cand.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    recognizedStrings.append(trimmed)
                }
            }
        }

        if faceCount > 0 {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "face_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: nil,
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: false,
                screenRecapture: nil
            )
        }
        if humanCount > 0 {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "human_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: nil,
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: false,
                screenRecapture: nil
            )
        }
        if animalCount > 0 {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "living_animal_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: nil,
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: false,
                screenRecapture: nil
            )
        }

        // PII regex OCR check catches credit cards (Luhn), SSNs, passport MRZ, DL, plates even in 1–2 blocks
        if let piiReason = Self.detectPII(inStrings: recognizedStrings) {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: piiReason,
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: piiReason,
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: false,
                screenRecapture: nil
            )
        }

        if significantTextBlocks > Self.maxAllowedTextBlocks {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "dense_text_pii_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: "dense_text_pii_detected",
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: false,
                screenRecapture: nil
            )
        }

        // Apple SensitiveContentAnalysis on-device NSFW gate
        let sensitivity = try await evaluateSensitiveContent(cgImage: uprightCGImage)
        if sensitivity.isSensitive {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "sensitive_content_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: nil,
                sensitiveContentFlagged: true,
                sensitivityPolicyActive: sensitivity.policyActive,
                screenRecapture: nil
            )
        }

        // Multi-signal anti-screen recapture check (LiDAR depth planarity + RGB Moiré/emissive)
        let recapture = evaluateAntiScreenRecapture(uprightCGImage: uprightCGImage, depthMap: depthMap)
        if recapture.isScreenRecapture {
            return PrivacyGateResult(
                approved: false,
                rejectionReason: "screen_recapture_detected",
                detectedFaces: faceCount,
                detectedHumans: humanCount,
                detectedAnimals: animalCount,
                detectedTextBlocks: significantTextBlocks,
                detectedPIICategory: nil,
                sensitiveContentFlagged: false,
                sensitivityPolicyActive: sensitivity.policyActive,
                screenRecapture: recapture
            )
        }

        return PrivacyGateResult(
            approved: true,
            rejectionReason: nil,
            detectedFaces: 0,
            detectedHumans: 0,
            detectedAnimals: 0,
            detectedTextBlocks: significantTextBlocks,
            detectedPIICategory: nil,
            sensitiveContentFlagged: false,
            sensitivityPolicyActive: sensitivity.policyActive,
            screenRecapture: recapture
        )
    }

    /// Isolates the primary foreground object via `VNGenerateForegroundInstanceMaskRequest` and
    /// composites it strictly onto an exact `#808080` (RGB 128, 128, 128) 784x784 sRGB matte canvas.
    public func isolateForegroundOntoNeutralMatte(uprightCGImage: CGImage) throws -> CGImage {
        let maskReq = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: uprightCGImage, orientation: .up, options: [:])
        try handler.perform([maskReq])

        guard let observation = maskReq.results?.first, !observation.allInstances.isEmpty else {
            throw ScanmonCaptureError.privacyGateRejected(reason: "no_foreground_subject_detected")
        }

        let selectedInstances = selectPrimaryForegroundInstances(observation: observation)
        let maskedPixelBuffer = try observation.generateMaskedImage(
            ofInstances: selectedInstances,
            from: handler,
            croppedToInstancesExtent: true
        )

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ciContext = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: colorSpace,
            .outputColorSpace: colorSpace,
        ])
        let maskedCI = CIImage(cvPixelBuffer: maskedPixelBuffer)
        let maskedExtent = maskedCI.extent.integral
        guard !maskedExtent.isEmpty,
              let maskedCG = ciContext.createCGImage(maskedCI, from: maskedExtent) else {
            throw ScanmonCaptureError.encodingFailed
        }

        // Composite strictly onto exact #808080 (RGB 128, 128, 128) 784x784 neutral matte
        let dim = Self.targetDimension
        guard let ctx = CGContext(
            data: nil,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw ScanmonCaptureError.encodingFailed
        }

        let matteComponent = CGFloat(Self.neutralMatteByte) / 255.0
        ctx.setFillColor(red: matteComponent, green: matteComponent, blue: matteComponent, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: dim, height: dim))

        // Aspect-fit foreground subject centered inside 88% safe frame on the #808080 matte
        let maxSubjectSpan = CGFloat(dim) * 0.88
        let srcW = CGFloat(maskedCG.width)
        let srcH = CGFloat(maskedCG.height)
        let scale = min(maxSubjectSpan / max(1.0, srcW), maxSubjectSpan / max(1.0, srcH))
        let drawW = srcW * scale
        let drawH = srcH * scale
        let drawRect = CGRect(
            x: (CGFloat(dim) - drawW) * 0.5,
            y: (CGFloat(dim) - drawH) * 0.5,
            width: drawW,
            height: drawH
        )

        ctx.interpolationQuality = .high
        ctx.draw(maskedCG, in: drawRect)

        guard let mattedCG = ctx.makeImage() else {
            throw ScanmonCaptureError.encodingFailed
        }
        return mattedCG
    }

    /// Selects the primary foreground instance closest to the center reticle when multiple
    /// salient objects are segmented by `VNGenerateForegroundInstanceMaskRequest`.
    private func selectPrimaryForegroundInstances(observation: VNInstanceMaskObservation) -> IndexSet {
        let all = observation.allInstances
        if all.count <= 1 {
            return all
        }

        let maskBuffer = observation.instanceMask
        guard CVPixelBufferGetPixelFormatType(maskBuffer) == kCVPixelFormatType_OneComponent8 else {
            return all
        }
        CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(maskBuffer)
        let height = CVPixelBufferGetHeight(maskBuffer)
        guard width > 0, height > 0, let baseAddr = CVPixelBufferGetBaseAddress(maskBuffer) else {
            return all
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(maskBuffer)
        let ptr = baseAddr.assumingMemoryBound(to: UInt8.self)

        // Direct center hit takes priority if an instance spans the reticle center
        let cx = width / 2
        let cy = height / 2
        let centerLabel = Int(ptr[cy * bytesPerRow + cx])
        if centerLabel > 0 && all.contains(centerLabel) {
            return IndexSet(integer: centerLabel)
        }

        // Otherwise choose instance minimizing centroid distance to center with area tie-breaker
        var sums: [Int: (sx: Double, sy: Double, count: Int)] = [:]
        let strideStep = max(1, min(width, height) / 96)
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let label = Int(ptr[y * bytesPerRow + x])
                if label > 0 && all.contains(label) {
                    var cur = sums[label] ?? (0.0, 0.0, 0)
                    cur.sx += Double(x) / Double(width)
                    cur.sy += Double(y) / Double(height)
                    cur.count += 1
                    sums[label] = cur
                }
                x += strideStep
            }
            y += strideStep
        }

        var bestLabel: Int?
        var bestScore = Double.infinity
        for (label, acc) in sums where acc.count > 0 {
            let meanX = acc.sx / Double(acc.count)
            let meanY = acc.sy / Double(acc.count)
            let dist = hypot(meanX - 0.5, meanY - 0.5)
            // Favor centered, larger subjects
            let score = dist - min(0.15, Double(acc.count) * 0.0002)
            if score < bestScore {
                bestScore = score
                bestLabel = label
            }
        }

        if let bestLabel {
            return IndexSet(integer: bestLabel)
        }
        return all
    }

    /// Encodes a 784x784 foreground-matted `#808080` sRGB JPEG with ZERO EXIF/GPS metadata,
    /// stepping compression quality down to strictly satisfy `<= 262,144` bytes.
    public func encodeMetadataFreeSquareJPEG(mattedCGImage: CGImage) throws -> Data {
        let qualitySteps: [CGFloat] = [0.82, 0.72, 0.60, 0.48, 0.36]
        for quality in qualitySteps {
            if let data = writeMetadataFreeJPEG(cgImage: mattedCGImage, quality: quality),
               data.count <= Self.maxUploadBytes {
                return data
            }
        }
        throw ScanmonCaptureError.payloadExceededCap(bytes: Self.maxUploadBytes)
    }

    /// Full upright orientation -> `#808080` foreground matte isolation -> EXIF-free 784x784 JPEG.
    public func encodeSanitizedSquareJPEG(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .right
    ) throws -> Data {
        let uprightCG = try createUprightCGImage(from: pixelBuffer, orientation: orientation)
        let mattedCG = try isolateForegroundOntoNeutralMatte(uprightCGImage: uprightCG)
        return try encodeMetadataFreeSquareJPEG(mattedCGImage: mattedCG)
    }

    /// Full end-to-end on-device sanitization pipeline executed off-`@MainActor`.
    public func sanitizeFrame(
        rgbBuffer: CVPixelBuffer,
        depthBuffer: CVPixelBuffer?,
        orientation: CGImagePropertyOrientation = .right
    ) async throws -> SanitizedCapturePayload {
        let uprightCG = try createUprightCGImage(from: rgbBuffer, orientation: orientation)
        let gate = try await evaluatePrivacyGate(uprightCGImage: uprightCG, depthMap: depthBuffer)
        guard gate.approved else {
            throw ScanmonCaptureError.privacyGateRejected(reason: gate.rejectionReason ?? "policy_blocked")
        }

        let mattedCG = try isolateForegroundOntoNeutralMatte(uprightCGImage: uprightCG)
        let jpegData = try encodeMetadataFreeSquareJPEG(mattedCGImage: mattedCG)
        let scaleCm = depthBuffer.flatMap { estimateCenterScaleCm(depthMap: $0) }

        return SanitizedCapturePayload(
            jpegData: jpegData,
            width: Self.targetDimension,
            height: Self.targetDimension,
            estimatedScaleCm: scaleCm,
            sensorDepthAvailable: depthBuffer != nil,
            exifStripped: true,
            foregroundMatteHex: Self.neutralMatteHex
        )
    }

    /// Estimates central object physical scale (cm) from ARKit LiDAR sceneDepth map.
    public func estimateCenterScaleCm(depthMap: CVPixelBuffer) -> Float? {
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        guard width > 0, height > 0, let baseAddr = CVPixelBufferGetBaseAddress(depthMap) else {
            return nil
        }
        let floatPtr = baseAddr.assumingMemoryBound(to: Float32.self)
        let rowFloats = CVPixelBufferGetBytesPerRow(depthMap) / MemoryLayout<Float32>.stride

        let cx = width / 2
        let cy = height / 2
        var sumMeters: Float = 0.0
        var count: Int = 0

        for dy in -2...2 {
            let y = max(0, min(height - 1, cy + dy))
            for dx in -2...2 {
                let x = max(0, min(width - 1, cx + dx))
                let z = floatPtr[y * rowFloats + x]
                if z.isFinite && z > 0.12 && z < 4.5 {
                    sumMeters += z
                    count += 1
                }
            }
        }
        guard count > 0 else { return nil }
        let avgDistMeters = sumMeters / Float(count)
        let approxSpanCm = avgDistMeters * 0.52 * 100.0
        return max(4.0, min(180.0, approxSpanCm))
    }

    private func writeMetadataFreeJPEG(cgImage: CGImage, quality: CGFloat) -> Data? {
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            outData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        // Only lossy compression quality is supplied; EXIF, TIFF, GPS dictionaries are strictly omitted.
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
        ]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return outData as Data
    }
}

/// CoreHaptics tactile controller for combat impacts, electric chains, and creature petting.
@MainActor
public final class ScanmonHapticsController {
    private var engine: CHHapticEngine?

    public init() {}

    public func prepareIfSupported() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            do {
                let created = try CHHapticEngine()
                created.playsHapticsOnly = true
                try created.start()
                engine = created
            } catch {
                engine = nil
            }
        }
    }

    public func play(_ kind: ScanmonHapticKind) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            prepareIfSupported()
        }
        guard let engine else { return }

        let events: [CHHapticEvent]
        switch kind {
        case .light:
            events = [makeTransient(intensity: 0.45, sharpness: 0.5, at: 0.0)]
        case .medium:
            events = [makeTransient(intensity: 0.72, sharpness: 0.65, at: 0.0)]
        case .heavy:
            events = [makeTransient(intensity: 0.95, sharpness: 0.85, at: 0.0)]
        case .pet:
            events = [
                makeTransient(intensity: 0.35, sharpness: 0.25, at: 0.0),
                makeTransient(intensity: 0.28, sharpness: 0.20, at: 0.11),
            ]
        case .electricChain:
            events = [
                makeTransient(intensity: 0.65, sharpness: 0.95, at: 0.0),
                makeTransient(intensity: 0.55, sharpness: 0.90, at: 0.06),
                makeTransient(intensity: 0.75, sharpness: 1.00, at: 0.12),
            ]
        case .hydrantRupture:
            events = [
                makeTransient(intensity: 1.00, sharpness: 0.80, at: 0.0),
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35),
                    ],
                    relativeTime: 0.04,
                    duration: 0.22
                ),
            ]
        }

        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Non-fatal haptic playback failure
        }
    }

    private func makeTransient(intensity: Float, sharpness: Float, at time: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }
}

/// Objective-C bridge callback protocol implemented by `ScanmonCapturePlugin.mm`.
@objc public protocol ScanmonCaptureBridgeDelegate: AnyObject {
    @objc func scanmonCaptureBridge(
        _ bridge: ScanmonCaptureBridge,
        didCompleteCapture jpegData: Data,
        scaleCmHint: Float,
        sensorDepthAvailable: Bool
    )

    @objc func scanmonCaptureBridge(
        _ bridge: ScanmonCaptureBridge,
        didRejectCapture reason: String
    )
}

/// Single-owner iOS camera capture, privacy gate & haptics bridge exposed cleanly to Obj-C++.
/// All blocking AVCaptureSession lifecycle calls run on a dedicated serial `cameraQueue`,
/// and all Vision/SensitiveContentAnalysis/CoreImage/JPEG work runs on `Task.detached`.
@objcMembers
public final class ScanmonCaptureBridge: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    public enum ActiveCameraBackend: Int, Sendable, Equatable {
        case idle = 0
        case arKitLiDAR = 1
        case avFoundationFallback = 2
    }

    public static let shared = ScanmonCaptureBridge()

    private let cameraQueue = DispatchQueue(label: "com.scanmon.capture.camera", qos: .userInitiated)
    private let stateLock = NSLock()
    private let sanitizer = ScanmonFrameSanitizer()
    private let speedMonitor = ScanmonSpeedMonitor()

    private var _activeBackend: ActiveCameraBackend = .idle
    private var _arSession: ARSession?
    private var _captureSession: AVCaptureSession?
    private var _videoOutput: AVCaptureVideoDataOutput?
    private var _latestFallbackBuffer: CVPixelBuffer?
    private var _isSanitizing: Bool = false
    private weak var _delegate: (any ScanmonCaptureBridgeDelegate)?

    @MainActor
    private lazy var haptics = ScanmonHapticsController()

    public override init() {
        super.init()
        Task { @MainActor in
            self.haptics.prepareIfSupported()
        }
    }

    @objc public weak var delegate: (any ScanmonCaptureBridgeDelegate)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _delegate
        }
        set {
            stateLock.lock()
            _delegate = newValue
            stateLock.unlock()
        }
    }

    public var activeBackend: ActiveCameraBackend {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _activeBackend
    }

    @objc public var currentSpeedMetersPerSecond: Double {
        speedMonitor.currentSpeedMetersPerSecond
    }

    @objc public func updateCurrentSpeedMetersPerSecond(_ speedMps: Double) {
        speedMonitor.setOverrideSpeedMetersPerSecond(speedMps >= 0.0 ? speedMps : nil)
    }

    /// True on LiDAR-equipped iPhones where ARSession delivers both RGB + sceneDepth.
    @objc public var supportsLiDARSingleOwnerAR: Bool {
        ARWorldTrackingConfiguration.isSupported
            && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    /// Starts strictly ONE camera owner: ARSession on LiDAR devices, or mutually exclusive
    /// AVCaptureSession fallback on non-LiDAR devices. Executes off `@MainActor` on `cameraQueue`.
    @objc public func startCameraSession() {
        speedMonitor.startMonitoringIfAuthorized()
        let useLiDAR = supportsLiDARSingleOwnerAR

        cameraQueue.async { [weak self] in
            guard let self else { return }
            self.teardownCameraLockedOnCameraQueue()

            if useLiDAR {
                let session = ARSession()
                let config = ARWorldTrackingConfiguration()
                config.frameSemantics.insert(.sceneDepth)
                config.worldAlignment = .gravity
                session.run(config, options: [.resetTracking, .removeExistingAnchors])

                self.stateLock.lock()
                self._arSession = session
                self._activeBackend = .arKitLiDAR
                self.stateLock.unlock()
            } else {
                let session = AVCaptureSession()
                session.beginConfiguration()
                session.sessionPreset = .photo
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(input) {
                    session.addInput(input)
                }
                let videoOut = AVCaptureVideoDataOutput()
                videoOut.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                ]
                videoOut.alwaysDiscardsLateVideoFrames = true
                videoOut.setSampleBufferDelegate(self, queue: self.cameraQueue)
                if session.canAddOutput(videoOut) {
                    session.addOutput(videoOut)
                }
                session.commitConfiguration()
                session.startRunning()

                self.stateLock.lock()
                self._captureSession = session
                self._videoOutput = videoOut
                self._activeBackend = .avFoundationFallback
                self.stateLock.unlock()
            }
        }
    }

    /// Immediately pauses/stops whichever camera backend owns the hardware.
    /// Runs AVCaptureSession teardown off `@MainActor` on `cameraQueue`.
    @objc public func releaseCameraImmediately() {
        speedMonitor.stopMonitoring()
        cameraQueue.async { [weak self] in
            self?.teardownCameraLockedOnCameraQueue()
        }
    }

    private func teardownCameraLockedOnCameraQueue() {
        stateLock.lock()
        let ar = _arSession
        let av = _captureSession
        _arSession = nil
        _captureSession = nil
        _videoOutput = nil
        _latestFallbackBuffer = nil
        _activeBackend = .idle
        stateLock.unlock()

        ar?.pause()
        if let av, av.isRunning {
            av.stopRunning()
        }
    }

    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        stateLock.lock()
        _latestFallbackBuffer = pixelBuffer
        stateLock.unlock()
    }

    /// Obj-C++ Godot singleton entrypoint: checks driving lock, grabs the active camera frame,
    /// IMMEDIATELY tears down the camera hardware, runs the full off-@MainActor privacy +
    /// `#808080` matte isolation + JPEG sanitization pipeline, and notifies `delegate`.
    @objc public func captureSanitizedFrame() {
        if speedMonitor.isDrivingSpeedLockActive {
            releaseCameraImmediately()
            notifyRejected("driving_speed_lock_active")
            return
        }

        stateLock.lock()
        if _isSanitizing {
            stateLock.unlock()
            notifyRejected("capture_already_in_progress")
            return
        }
        _isSanitizing = true
        stateLock.unlock()

        cameraQueue.async { [weak self] in
            guard let self else { return }

            self.stateLock.lock()
            let backend = self._activeBackend
            let ar = self._arSession
            let fallbackBuffer = self._latestFallbackBuffer
            self.stateLock.unlock()

            let rgbBox: SendablePixelBufferBox
            let depthBox: SendablePixelBufferBox?

            switch backend {
            case .arKitLiDAR:
                guard let frame = ar?.currentFrame else {
                    self.teardownCameraLockedOnCameraQueue()
                    self.finishSanitizing()
                    self.notifyRejected("no_frame_available")
                    return
                }
                rgbBox = SendablePixelBufferBox(frame.capturedImage)
                depthBox = frame.sceneDepth.map { SendablePixelBufferBox($0.depthMap) }

            case .avFoundationFallback:
                guard let buf = fallbackBuffer else {
                    self.teardownCameraLockedOnCameraQueue()
                    self.finishSanitizing()
                    self.notifyRejected("no_frame_available")
                    return
                }
                rgbBox = SendablePixelBufferBox(buf)
                depthBox = nil

            case .idle:
                self.finishSanitizing()
                self.notifyRejected("camera_session_not_active")
                return
            }

            // Mandatory immediate camera teardown BEFORE Vision / JPEG work
            self.teardownCameraLockedOnCameraQueue()
            self.speedMonitor.stopMonitoring()

            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                defer { self.finishSanitizing() }
                do {
                    let payload = try await self.sanitizer.sanitizeFrame(
                        rgbBuffer: rgbBox.buffer,
                        depthBuffer: depthBox?.buffer,
                        orientation: .right
                    )
                    self.triggerHaptic(ScanmonHapticKind.light.rawValue)
                    self.notifyCompleted(payload)
                } catch let err as ScanmonCaptureError {
                    switch err {
                    case .privacyGateRejected(let reason):
                        self.notifyRejected(reason)
                    case .payloadExceededCap:
                        self.notifyRejected("payload_exceeded_256kb_cap")
                    case .encodingFailed:
                        self.notifyRejected("encoding_failed")
                    case .noFrameAvailable:
                        self.notifyRejected("no_frame_available")
                    case .cameraBusy:
                        self.notifyRejected("camera_busy")
                    }
                } catch {
                    self.notifyRejected("capture_pipeline_error")
                }
            }
        }
    }

    private func snapshotActiveARSession() -> (ActiveCameraBackend, ARSession?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (_activeBackend, _arSession)
    }

    /// Swift async API: captures current ARFrame RGB + LiDAR depth, immediately pauses ARSession,
    /// and runs full off-@MainActor privacy + `#808080` matte sanitization.
    public func captureAndSanitizeFromActiveARSession() async throws -> SanitizedCapturePayload {
        if speedMonitor.isDrivingSpeedLockActive {
            releaseCameraImmediately()
            throw ScanmonCaptureError.privacyGateRejected(reason: "driving_speed_lock_active")
        }

        let (backend, session) = snapshotActiveARSession()

        guard backend == .arKitLiDAR, let session else {
            throw ScanmonCaptureError.cameraBusy
        }
        guard let frame = session.currentFrame else {
            releaseCameraImmediately()
            throw ScanmonCaptureError.noFrameAvailable
        }

        let rgbBox = SendablePixelBufferBox(frame.capturedImage)
        let depthBox = frame.sceneDepth.map { SendablePixelBufferBox($0.depthMap) }

        releaseCameraImmediately()

        let sanitizer = self.sanitizer
        let payload = try await Task.detached(priority: .userInitiated) {
            try await sanitizer.sanitizeFrame(
                rgbBuffer: rgbBox.buffer,
                depthBuffer: depthBox?.buffer,
                orientation: .right
            )
        }.value

        triggerHaptic(ScanmonHapticKind.light.rawValue)
        return payload
    }

    /// Swift async API: sanitizes a pixel buffer from the mutually exclusive AVCaptureSession fallback.
    public func sanitizeFallbackPixelBuffer(_ pixelBuffer: CVPixelBuffer) async throws -> SanitizedCapturePayload {
        if speedMonitor.isDrivingSpeedLockActive {
            releaseCameraImmediately()
            throw ScanmonCaptureError.privacyGateRejected(reason: "driving_speed_lock_active")
        }

        releaseCameraImmediately()

        let rgbBox = SendablePixelBufferBox(pixelBuffer)
        let sanitizer = self.sanitizer
        let payload = try await Task.detached(priority: .userInitiated) {
            try await sanitizer.sanitizeFrame(
                rgbBuffer: rgbBox.buffer,
                depthBuffer: nil,
                orientation: .right
            )
        }.value

        triggerHaptic(ScanmonHapticKind.light.rawValue)
        return payload
    }

    @objc public func triggerHaptic(_ rawKind: String) {
        let kind = ScanmonHapticKind(rawValue: rawKind) ?? .light
        Task { @MainActor [weak self] in
            self?.haptics.play(kind)
        }
    }

    private func finishSanitizing() {
        stateLock.lock()
        _isSanitizing = false
        stateLock.unlock()
    }

    private func notifyCompleted(_ payload: SanitizedCapturePayload) {
        let currentDelegate = delegate
        currentDelegate?.scanmonCaptureBridge(
            self,
            didCompleteCapture: payload.jpegData,
            scaleCmHint: payload.estimatedScaleCm ?? 12.0,
            sensorDepthAvailable: payload.sensorDepthAvailable
        )
    }

    private func notifyRejected(_ reason: String) {
        let currentDelegate = delegate
        currentDelegate?.scanmonCaptureBridge(self, didRejectCapture: reason)
    }
}
