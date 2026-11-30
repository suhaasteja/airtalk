import CoreMotion
import SwiftUI

/// Whether the phone is lying flat (on a table between two people) or held up in a hand.
@MainActor
final class PhonePose: ObservableObject {
    @Published private(set) var isFlat = true
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.3
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let g = data?.gravity else { return }
            // Hysteresis so the layout doesn't flicker around 45°.
            let z = abs(g.z)
            if self.isFlat, z < 0.6 { self.isFlat = false }
            else if !self.isFlat, z > 0.85 { self.isFlat = true }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }
}
