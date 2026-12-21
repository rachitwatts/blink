import XCTest
@testable import Blink

final class CallDetectorTests: BlinkTestCase {

    override func setUp() async throws {
        try await super.setUp()
        CallDetector.shared.setCallContext(.none)
    }

    override func tearDown() async throws {
        CallDetector.shared.setCallContext(.none)
        try await super.tearDown()
    }

    func testInitialStateIsNone() {
        let detector = CallDetector.shared
        XCTAssertEqual(detector.callContext, .none)
        XCTAssertFalse(detector.isOnCall)
        XCTAssertFalse(detector.isScreenSharing)
    }

    func testOnCallState() {
        let detector = CallDetector.shared
        detector.setCallContext(.onCall("Zoom"))

        XCTAssertEqual(detector.callContext, .onCall("Zoom"))
        XCTAssertTrue(detector.isOnCall)
        XCTAssertFalse(detector.isScreenSharing)
    }

    func testScreenSharingState() {
        let detector = CallDetector.shared
        detector.setCallContext(.screenSharing)

        XCTAssertEqual(detector.callContext, .screenSharing)
        XCTAssertTrue(detector.isOnCall)
        XCTAssertTrue(detector.isScreenSharing)
    }

    func testSpeechServicesRecordingAndPlaybackAreNotCalls() {
        var evidence = CallEvidence()
        evidence.addAudio(bundleID: "com.apple.corespeechd", input: true, output: true)
        evidence.addAudio(bundleID: "com.apple.Siri", input: true, output: true)
        evidence.addAudio(bundleID: "com.apple.VoiceMemos", input: true, output: true)
        evidence.addAudio(bundleID: "com.apple.Music", input: false, output: true)
        evidence.addAudio(bundleID: "com.google.Chrome", input: false, output: true)
        evidence.addAudio(bundleID: "us.zoom.xos", input: true, output: false)
        evidence.addAudio(bundleID: "com.apple.Safari", input: true, output: false)
        evidence.addAudio(bundleID: "com.google.Chrome.helperFake", input: true, output: true)
        evidence.addWindow(bundleID: "com.google.Chrome", title: "Zoom meeting tips - YouTube")
        XCTAssertNil(evidence.match())
    }

    func testNativeClientsNeedBothAudioDirections() {
        for (id, name) in [("us.zoom.xos", "Zoom"), ("com.microsoft.teams2", "Teams"),
                           ("com.apple.FaceTime", "FaceTime"), ("com.cisco.webex2", "Webex")] {
            var evidence = CallEvidence()
            evidence.addAudio(bundleID: id, input: false, output: true)
            XCTAssertNil(evidence.match())
            evidence.addAudio(bundleID: id, input: true, output: false)
            XCTAssertEqual(evidence.match()?.service, name)
        }
    }

    func testMutedMeetNeedsPlaybackAndAnActualMeetingTitle() {
        var evidence = CallEvidence()
        evidence.addWindow(bundleID: "com.google.Chrome", title: "Meet - abc-defg-hij")
        XCTAssertNil(evidence.match())
        evidence.addAudio(bundleID: "com.google.Chrome.helper", input: false, output: true)
        XCTAssertEqual(evidence.match()?.service, "Google Meet")
    }

    func testBrowserHelpersAndRedactedTitles() {
        var evidence = CallEvidence()
        evidence.addAudio(bundleID: "com.microsoft.edgemac.helper.renderer", input: true, output: false)
        evidence.addAudio(bundleID: "com.microsoft.edgemac", input: false, output: true)
        XCTAssertEqual(evidence.match()?.service, "Edge")
        evidence.addWindow(bundleID: "com.microsoft.edgemac", title: "Voice recorder")
        XCTAssertNil(evidence.match())
    }

    func testMeetingContinuesWhenSwitchingTabsButNotBrowsers() {
        var meeting = CallEvidence()
        meeting.addWindow(bundleID: "com.google.Chrome", title: "Meet – Example")
        meeting.addAudio(bundleID: "com.google.Chrome", input: true, output: true)
        let match = meeting.match()
        for id in ["com.google.Chrome", "com.apple.Safari"] {
            var evidence = CallEvidence()
            evidence.addWindow(bundleID: id, title: "Example document")
            evidence.addAudio(bundleID: id, input: true, output: true)
            XCTAssertEqual(evidence.match(continuing: match)?.service, id == "com.google.Chrome" ? "Google Meet" : nil)
        }
    }

    func testOneMissingSampleIsNotTheEndOfACall() {
        let detector = CallDetector.shared
        var evidence = CallEvidence()
        evidence.addAudio(bundleID: "us.zoom.xos", input: true, output: true)
        detector.update(sharing: false, enabled: true, evidence: evidence)
        detector.update(sharing: false, enabled: true, evidence: CallEvidence())
        XCTAssertEqual(detector.callContext, .onCall("Zoom"))
        detector.update(sharing: false, enabled: true, evidence: CallEvidence())
        XCTAssertEqual(detector.callContext, .none)
    }

    func testSharingTakesPriorityEvenWithDetectionDisabled() {
        let detector = CallDetector.shared
        var evidence = CallEvidence()
        evidence.addAudio(bundleID: "us.zoom.xos", input: true, output: true)
        detector.update(sharing: true, enabled: true, evidence: evidence)
        XCTAssertEqual(detector.callContext, .screenSharing)
        detector.update(sharing: false, enabled: true, evidence: evidence)
        XCTAssertEqual(detector.callContext, .onCall("Zoom"))
        detector.update(sharing: false, enabled: false, evidence: evidence)
        XCTAssertEqual(detector.callContext, .none)
        detector.update(sharing: true, enabled: false, evidence: evidence)
        XCTAssertEqual(detector.callContext, .screenSharing)
    }
}
