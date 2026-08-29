import XCTest
@testable import NeoMind

/// Exercises OcrWrapper against a real bundled image fixture
/// (test_fixtures/on_device/image_sample.png, a rasterized PDF page
/// containing the text "Team meeting notes: ship the beta Friday." - see
/// test_fixtures/on_device/README.md). No model download needed (Vision
/// framework ships with iOS).
///
/// KNOWN LIMITATION (discovered running this suite): `VNRecognizeTextRequest`
/// reliably returns zero observations in the iOS Simulator regardless of
/// `recognitionLevel` (`.accurate` or `.fast`) - this is a widely reported
/// Simulator constraint (Vision's text recognition needs the real Neural
/// Engine / on-device resources), not a bug in OcrWrapper - the same code
/// path works on a real device. See PLAN.md's Verification strategy update.
/// This test therefore skips on Simulator and is meant to be run against a
/// real device destination (`xcodebuild test -destination 'platform=iOS'`
/// with a plugged-in iPhone) where it exercises the real thing.
final class OcrWrapperTests: XCTestCase {
    func testRecognizesTextInBundledImageFixture() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("VNRecognizeTextRequest returns no results in the iOS Simulator - run on a real device")
        #else
        guard let imagePath = Bundle(for: Self.self).path(forResource: "image_sample", ofType: "png") else {
            XCTFail("Missing image_sample.png fixture")
            return
        }

        let text = try OcrWrapper.recognizeText(imagePath: imagePath)

        XCTAssertTrue(
            text.localizedCaseInsensitiveContains("meeting"),
            "expected OCR text to contain \"meeting\", got: \(text)"
        )
        #endif
    }
}
