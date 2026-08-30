import XCTest
@testable import Arya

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

    /// Phase 6 decision 7: `classify` is a *distinct* on-device signal from
    /// `recognizeText` (what the image depicts, not what it says), used
    /// even for text-free photos. `VNClassifyImageRequest` is a different
    /// Vision request type than `VNRecognizeTextRequest` and isn't known
    /// to share the latter's Simulator-only zero-results limitation, so
    /// this isn't skipped there - it only asserts the call completes
    /// without throwing and returns a String, since the only bundled
    /// fixture (a rendered text page, not a real-world photo) doesn't
    /// give a meaningful string to assert specific labels against - a
    /// proper photo fixture would be needed for that, see
    /// test_fixtures/on_device/README.md.
    /// Phase 6 decision 7: `classify` is a *distinct* on-device signal from
    /// `recognizeText` (what the image depicts, not what it says), used
    /// even for text-free photos. Discovered running this suite:
    /// `VNClassifyImageRequest` has its *own* Simulator limitation, distinct
    /// from `VNRecognizeTextRequest`'s (silent empty results) - it throws
    /// "Failed to create espresso context" (a Core ML backend issue) on
    /// Simulator instead, so this is skipped there too, same as OCR's test
    /// above. Run on a real device to actually exercise it.
    func testClassifiesBundledImageFixtureWithoutThrowing() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("VNClassifyImageRequest fails to create a Core ML context in the iOS Simulator - run on a real device")
        #else
        guard let imagePath = Bundle(for: Self.self).path(forResource: "image_sample", ofType: "png") else {
            XCTFail("Missing image_sample.png fixture")
            return
        }

        let description = try OcrWrapper.classify(imagePath: imagePath)
        XCTAssertNotNil(description as String?)
        #endif
    }
}
