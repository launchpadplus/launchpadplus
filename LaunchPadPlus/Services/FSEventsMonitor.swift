import Foundation
import CoreServices

class FSEventsMonitor {
    static let shared = FSEventsMonitor()

    private var eventStream: FSEventStreamRef?
    private var isMonitoring = false
    private let monitoredPaths = ["/Applications", "/System/Applications"]
    private var debounceTimer: DispatchWorkItem?

    var onAppChanged: (() -> Void)?

    private init() {}

    func startMonitoring() {
        guard !isMonitoring else { return }

        let callback: FSEventStreamCallback = { (
            streamRef,
            contextInfo,
            numEvents,
            eventPaths,
            eventFlags,
            eventIds
        ) in
            guard let contextInfo = contextInfo else { return }
            let monitor = Unmanaged<FSEventsMonitor>.fromOpaque(contextInfo).takeUnretainedValue()

            let pathsPointer = eventPaths.assumingMemoryBound(to: UnsafePointer<CChar>?.self)
            let flags = UnsafeBufferPointer(start: eventFlags, count: numEvents)

            var shouldNotify = false

            for index in 0..<numEvents {
                guard let cPath = pathsPointer[index] else { continue }
                let path = String(cString: cPath)
                let flag = flags[index]

                let isAppRelated = path.hasSuffix(".app") ||
                                   path.contains(".app/") ||
                                   (path.contains("/Applications/") && !path.contains(".app"))

                if isAppRelated {
                    let hasRelevantFlag = (flag & UInt32(kFSEventStreamEventFlagItemRemoved)) != 0 ||
                                         (flag & UInt32(kFSEventStreamEventFlagItemRenamed)) != 0 ||
                                         (flag & UInt32(kFSEventStreamEventFlagItemCreated)) != 0 ||
                                         (flag & UInt32(kFSEventStreamEventFlagItemModified)) != 0

                    if hasRelevantFlag {
                        shouldNotify = true
                        break
                    }
                }
            }

            if shouldNotify {
                DispatchQueue.main.async {
                    monitor.debounceTimer?.cancel()
                    let workItem = DispatchWorkItem {
                        monitor.onAppChanged?()
                    }
                    monitor.debounceTimer = workItem
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: workItem)
                }
            }
        }

        let pathsToWatch = monitoredPaths as CFArray
        let selfPtr = Unmanaged.passRetained(self).toOpaque()

        var context = FSEventStreamContext(
            version: 0,
            info: selfPtr,
            retain: nil,
            release: { (info) in
                if let info = info {
                    Unmanaged<FSEventsMonitor>.fromOpaque(info).release()
                }
            },
            copyDescription: nil
        )

        eventStream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        )

        guard let stream = eventStream else {
            Logger.shared.logError("Failed to create FSEventStream")
            return
        }

        let queue = DispatchQueue(label: "com.launchpad.fsevents", qos: .utility)
        FSEventStreamSetDispatchQueue(stream, queue)

        if FSEventStreamStart(stream) {
            isMonitoring = true
        } else {
            Logger.shared.logError("Failed to start FSEventStream")
        }
    }

    func stopMonitoring() {
        guard isMonitoring, let stream = eventStream else { return }

        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)

        eventStream = nil
        isMonitoring = false
    }

    deinit {
        stopMonitoring()
    }
}
