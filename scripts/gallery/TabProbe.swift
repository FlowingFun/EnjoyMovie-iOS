import SwiftUI
import UIKit

// Simulator-only probe. Measure the longest main-loop gap across each switch.
// This records display-link callbacks, not GPU frame presentation times.
@MainActor final class TabProbe: NSObject {
    let session: Session
    let sequence = [1, 2, 1, 2, 3, 4, 0, 5, 2, 1, 0]
    var previous = 0.0, start = 0.0, worst = 0.0
    var step = -1
    var lines = ["round,tab,peakGapMs"]
    init(_ session: Session) {
        self.session = session
        super.init()
    }
    func run() {
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFramesPerSecond = 60
        link.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if step >= 0 { worst = max(worst, now - previous) }
        previous = now
        guard now - start >= 0.55 else { return }
        if step >= 0 {
            lines.append("\(step / sequence.count),\(sequence[step % sequence.count]),\(worst * 1000)")
        }
        step += 1
        if step == sequence.count * 4 {
            link.invalidate()
            try! lines.joined(separator: "\n").write(to: URL.documentsDirectory.appendingPathComponent("switches.csv"), atomically:true, encoding:.utf8)
            return
        }
        worst = 0
        start = now
        session.tab = sequence[step % sequence.count]
    }
}
