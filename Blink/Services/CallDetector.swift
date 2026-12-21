#if os(macOS)
import AppKit
import CoreAudio
import Combine

/// Input and output often live in different helpers of the same browser.
/// Match only known bundle families, never an arbitrary process name.
struct CallEvidence {
    enum Client: String, CaseIterable {
        case zoom = "Zoom", teams = "Teams", faceTime = "FaceTime", webex = "Webex"
        case slack = "Slack", discord = "Discord", whatsApp = "WhatsApp"
        case signal = "Signal", telegram = "Telegram", skype = "Skype"
        case chrome = "Chrome", safari = "Safari", edge = "Edge", firefox = "Firefox"
        case brave = "Brave", arc = "Arc"

        init?(bundleID: String) {
            let id = bundleID.lowercased()
            let base = id.hasSuffix(".helper") ? String(id.dropLast(7)) :
                id.components(separatedBy: ".helper.")[0]
            switch base {
            case "us.zoom.xos", "us.zoom.caphost", "us.zoom.zoomus": self = .zoom
            case "com.microsoft.teams", "com.microsoft.teams2": self = .teams
            case "com.apple.facetime", "com.apple.avconferenced": self = .faceTime
            case "com.cisco.webexmeetingsapp", "com.cisco.webex2", "cisco-systems.spark": self = .webex
            case "com.tinyspeck.slackmacgap": self = .slack
            case "com.hnc.discord": self = .discord
            case "net.whatsapp.whatsapp", "net.whatsapp.whatsapp-desktop": self = .whatsApp
            case "org.whispersystems.signal-desktop": self = .signal
            case "ru.keepcoder.telegram", "org.telegram.desktop": self = .telegram
            case "com.skype.skype": self = .skype
            case "com.google.chrome": self = .chrome
            case "com.apple.safari", "com.apple.webkit.gpu": self = .safari
            case "com.microsoft.edgemac": self = .edge
            case "org.mozilla.firefox", "org.mozilla.plugincontainer": self = .firefox
            case "com.brave.browser": self = .brave
            case "company.thebrowser.browser": self = .arc
            default: return nil
            }
        }

        var browser: Bool {
            switch self {
            case .chrome, .safari, .edge, .firefox, .brave, .arc: return true
            default: return false
            }
        }
    }

    private var inputs = Set<Client>()
    private var outputs = Set<Client>()
    private var meetings: [Client: String] = [:]
    private var readableTitles = Set<Client>()

    mutating func addAudio(bundleID: String, input: Bool, output: Bool) {
        guard let client = Client(bundleID: bundleID) else { return }
        if input { inputs.insert(client) }
        if output { outputs.insert(client) }
    }

    // Only keep a service label. Window titles can contain personal details.
    mutating func addWindow(bundleID: String, title: String) {
        guard let client = Client(bundleID: bundleID), !title.isEmpty else { return }
        readableTitles.insert(client)
        let text = title.lowercased().trimmingCharacters(in: .whitespaces)
        guard !text.contains("youtube") else { return }
        if client.browser && (text.hasPrefix("meet - ") || text.hasPrefix("meet – ")
            || text.hasPrefix("meet — ") || text.hasPrefix("meet.google.com/")) {
            meetings[client] = "Google Meet"
        } else if text.hasPrefix("zoom meeting") {
            meetings[client] = "Zoom"
        } else if text.hasPrefix("microsoft teams meeting") || text.contains("meeting | microsoft teams") {
            meetings[client] = "Teams"
        } else if text.hasPrefix("webex meeting") {
            meetings[client] = "Webex"
        }
    }

    struct Match {
        let client: Client
        let service: String
        let lastInputAt: Date?
    }

    func match(continuing previous: Match? = nil, now: Date = Date()) -> Match? {
        for client in Client.allCases where outputs.contains(client) {
            let prior = previous?.client == client ? previous : nil
            let hasInput = inputs.contains(client)
            let lastInput = hasInput ? now : prior?.lastInputAt
            // Native calls can release the mic on mute, but some apps leave
            // output open after hangup. Playback must not renew this grace.
            let muted = !client.browser && (lastInput.map { now.timeIntervalSince($0) < 15 * 60 } ?? false)
            let active = hasInput && (prior != nil || !client.browser || !readableTitles.contains(client))
            guard active || muted || meetings[client] != nil else { continue }
            // Keep manual breaks stable when switching browser tabs.
            let label = prior?.service ?? meetings[client] ?? client.rawValue
            return Match(client: client, service: label, lastInputAt: lastInput)
        }
        return nil
    }
}

@MainActor
final class CallDetector: ObservableObject, CallDetectorProtocol {
    static let shared = CallDetector()
    @Published private(set) var callContext: CallContext = .none
    var isOnCall: Bool { callContext != .none }
    var isScreenSharing: Bool { callContext == .screenSharing }

    private var pollTimer: AnyCancellable?
    private var lastMatch: CallEvidence.Match?
    private var missedSample = false
    private init() {}

    func start() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.publish(every: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.poll() }
        poll()
    }

    func stop() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    // A call can begin between the five-second polls. Only recheck an
    // apparent all-clear, so a second read can't end a hold prematurely.
    func refreshBeforeInterruption() {
        if pollTimer != nil && callContext == .none { poll() }
    }

    private func poll() {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let sharing = checkScreenSharing(windows)
        let enabled = Settings.shared.callDetectionEnabled
        var evidence = CallEvidence()
        if enabled {
            for window in windows {
                guard let title = window[kCGWindowName as String] as? String, !title.isEmpty,
                      let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                      let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { continue }
                evidence.addWindow(bundleID: id, title: title)
            }
            audioEvidence(into: &evidence)
        }
        update(sharing: sharing, enabled: enabled, evidence: evidence)
    }

    func update(sharing: Bool, enabled: Bool, evidence: CallEvidence, now: Date = Date()) {
        let match = enabled ? evidence.match(continuing: lastMatch, now: now) : nil
        let next: CallContext = sharing ? .screenSharing :
            (match.map { .onCall($0.service) } ?? .none)
        // A device change can briefly interrupt audio. Confirm the end of a
        // call on the next poll. Screen sharing always takes priority.
        if enabled, case .onCall = callContext, next == .none, !missedSample {
            missedSample = true
            return
        }
        lastMatch = match
        missedSample = false
        if next != callContext { callContext = next }
    }

    private func audioEvidence(into evidence: inout CallEvidence) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = property(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioObjectID>.stride
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size >= stride else { return }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        let result = processes.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, buffer.baseAddress!)
        }
        guard result == noErr else { return }
        for process in processes.prefix(Int(size) / stride) {
            let input = running(process, kAudioProcessPropertyIsRunningInput)
            let output = running(process, kAudioProcessPropertyIsRunningOutput)
            guard input || output, let id = bundleID(process) else { continue }
            evidence.addAudio(bundleID: id, input: input, output: output)
        }
    }

    private func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func running(_ process: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = property(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private func bundleID(_ process: AudioObjectID) -> String? {
        var address = property(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        if AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr,
           let id = value?.takeRetainedValue() as String?, !id.isEmpty { return id }
        var pid: pid_t = 0
        address = property(kAudioProcessPropertyPID)
        size = UInt32(MemoryLayout.size(ofValue: pid))
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &pid) == noErr else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    private func checkScreenSharing(_ windows: [[String: Any]]) -> Bool {
        if let dict = CGSessionCopyCurrentDictionary() as? [String: Any],
           dict["kCGSSessionScreenIsShared"] as? Bool == true { return true }
        for window in windows {
            guard let owner = window[kCGWindowOwnerName as String] as? String else { continue }
            if owner == "screensharingd" || owner == "screencaptureui" { return true }
            if owner == "controlcenter", let name = window[kCGWindowName as String] as? String,
               name.lowercased().contains("screen") { return true }
        }
        return false
    }

    #if DEBUG
    func setCallContext(_ context: CallContext) {
        lastMatch = nil
        missedSample = false
        callContext = context
    }
    #endif
}
#endif
