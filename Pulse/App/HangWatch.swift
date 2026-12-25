import Foundation

/// Writes down every time the main thread stops answering, for the crash
/// hunt (`ONLY=hunt` in Supporting/screenshots/capture.sh). Debug builds
/// started with `-PulseHangLog <path>` only.
enum HangWatch {
    static func install() {
        #if DEBUG
        guard let path = UserDefaults.standard.string(forKey: "PulseHangLog") else { return }
        FileManager.default.createFile(atPath: path, contents: nil)
        guard let file = FileHandle(forWritingAtPath: path) else { return }
        let thread = Thread {
            let answered = DispatchSemaphore(value: 0)
            while true {
                let asked = Date()
                DispatchQueue.main.async { answered.signal() }
                answered.wait()
                let stall = Date().timeIntervalSince(asked)
                if stall > 0.12 {
                    file.write(Data(String(format: "%.1f stalled %.0f ms\n", asked.timeIntervalSince1970, stall * 1000).utf8))
                }
                Thread.sleep(forTimeInterval: 0.03)
            }
        }
        thread.name = "HangWatch"
        thread.qualityOfService = .userInteractive
        thread.start()
        #endif
    }
}
