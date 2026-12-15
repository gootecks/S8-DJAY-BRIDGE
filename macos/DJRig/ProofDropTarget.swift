#if DEBUG
    import AppKit

    @MainActor
    struct ProofDropTarget {
        let windowFrame: CGRect
        let waveFrame: CGRect
        let point: CGPoint
        let scale: CGFloat
        private let wave: AXUIElement

        init?(djay: ProofDjay) {
            guard let wave = djay.wave() else { return nil }
            let windowFrame = ProofAX.frame(djay.window)
            let waveFrame = ProofAX.frame(wave)
            guard !windowFrame.isEmpty, !waveFrame.isEmpty, windowFrame.contains(waveFrame),
                  let scale = Self.screenScale(for: windowFrame) else { return nil }
            self.wave = wave
            self.windowFrame = windowFrame
            self.waveFrame = waveFrame
            point = CGPoint(x: waveFrame.midX, y: waveFrame.midY)
            self.scale = scale
            guard isCurrent(in: djay) else { return nil }
        }

        func isCurrent(in djay: ProofDjay) -> Bool {
            guard ProofAX.frame(djay.window) == windowFrame, Self.screenScale(for: windowFrame) == scale,
                  let current = djay.wave(), CFEqual(current, wave),
                  ProofAX.string(current, "AXDescription") == "Waveform, Deck 2",
                  ProofAX.frame(current) == waveFrame, let hit = ProofAX.hit(point), CFEqual(hit, current)
            else { return false }
            let hitWindow = NSWindow.windowNumber(at: ProofPointer.flip(point), belowWindowWithWindowNumber: 0)
            return hitWindow == Int(djay.windowID) && isVisibleWindow(djay)
        }

        static func appKitFrame(from frame: CGRect) -> CGRect {
            CGRect(origin: ProofPointer.flip(CGPoint(x: frame.minX, y: frame.maxY)), size: frame.size)
        }

        private static func screenScale(for frame: CGRect) -> CGFloat? {
            let appKit = appKitFrame(from: frame)
            let screens = NSScreen.screens.filter { $0.frame.contains(appKit) }
            guard screens.count == 1 else { return nil }
            return screens[0].backingScaleFactor
        }

        private func isVisibleWindow(_ djay: ProofDjay) -> Bool {
            guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
            else { return false }
            // Window-only screenshots do not show occluders. No other ordinary window
            // may overlap the sampled band, even if its center passes the live hit tests.
            for record in windows where record[kCGWindowLayer as String] as? Int == 0 {
                guard let dictionary = record[kCGWindowBounds as String] as? [String: Any],
                      let frame = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return false }
                guard frame.intersects(waveFrame) else { continue }
                return record[kCGWindowNumber as String] as? CGWindowID == djay.windowID &&
                    record[kCGWindowOwnerPID as String] as? pid_t == djay.pid && frame == windowFrame
            }
            return false
        }
    }
#endif
