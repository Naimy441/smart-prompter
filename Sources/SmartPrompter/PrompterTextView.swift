import AppKit
import SwiftUI

/// Fraction of the window height where the line being read sits.
let readingLine: CGFloat = 0.28

private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

/// Clip view that lets the first line scroll down to the reading line and the last line up to it.
final class FreeClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        let h = proposed.height
        let docH = documentView?.frame.height ?? 0
        r.origin.y = min(max(proposed.origin.y, -h * readingLine), max(-h * readingLine, docH - h * readingLine))
        return r
    }
}

final class PromptScrollView: NSScrollView {
    var lastUserScroll: TimeInterval = 0
    override func scrollWheel(with event: NSEvent) {
        lastUserScroll = now()
        super.scrollWheel(with: event)
    }
}

final class PromptTextView: NSTextView {
    var onClickChar: ((Int) -> Void)?
    override var acceptsFirstResponder: Bool { false }
    override func mouseDown(with event: NSEvent) {
        onClickChar?(characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

struct PrompterTextView: NSViewRepresentable {
    @ObservedObject var controller: PrompterController
    var fontSize: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeNSView(context: Context) -> PromptScrollView {
        let scroll = PromptScrollView()
        let clip = FreeClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false

        let tv = PromptTextView(usingTextLayoutManager: false)
        tv.isEditable = false
        tv.isSelectable = false
        tv.drawsBackground = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainerInset = NSSize(width: 30, height: 0)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.frame = NSRect(origin: .zero, size: scroll.contentSize)
        scroll.documentView = tv

        context.coordinator.attach(scroll: scroll, textView: tv)
        return scroll
    }

    func updateNSView(_ view: PromptScrollView, context: Context) {
        context.coordinator.update(text: controller.text, fontSize: fontSize)
    }

    static func dismantleNSView(_ view: PromptScrollView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
    }

    @MainActor
    final class Coordinator {
        let controller: PrompterController
        weak var scroll: PromptScrollView?
        weak var textView: PromptTextView?
        var timer: Timer?

        private var renderedText: String?
        private var renderedFont: CGFloat = 0
        private var renderedMatch = Int.min
        private var lastTick = now()
        private var snapNext = true
        private var lastPos = -1.0
        private var lastPosChange: TimeInterval = 0
        private var scrollVelocity: CGFloat = 0
        private var userScrolling = false
        private var lastVisibleReport: TimeInterval = 0

        private let bright = NSColor.white.withAlphaComponent(0.95)
        private let dim = NSColor.white.withAlphaComponent(0.30)
        private let accent = NSColor(calibratedRed: 0.55, green: 0.84, blue: 1.0, alpha: 1)
        private let cue = NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.32, alpha: 0.95)
        private let cueDim = NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.32, alpha: 0.35)

        init(controller: PrompterController) { self.controller = controller }

        func attach(scroll: PromptScrollView, textView: PromptTextView) {
            self.scroll = scroll
            self.textView = textView
            textView.onClickChar = { [weak self] c in
                guard let self else { return }
                let words = self.controller.words
                guard let i = words.lastIndex(where: { $0.range.location <= c }) else { return self.controller.jump(to: 0) }
                self.controller.jump(to: i)
            }
            let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }

        func update(text: String, fontSize: CGFloat) {
            guard text != renderedText || fontSize != renderedFont, let tv = textView else { return }
            if text != renderedText { snapNext = true }
            renderedText = text
            renderedFont = fontSize
            let para = NSMutableParagraphStyle()
            para.lineSpacing = fontSize * 0.28
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: bright,
                .paragraphStyle: para,
            ]))
            // Cues: smaller, spaced-out amber labels, with a little air above them.
            let cuePara = NSMutableParagraphStyle()
            cuePara.lineSpacing = fontSize * 0.2
            cuePara.paragraphSpacingBefore = fontSize * 0.35
            for r in controller.cueRanges where NSMaxRange(r) <= (tv.textStorage?.length ?? 0) {
                tv.textStorage?.addAttributes([
                    .font: NSFont.systemFont(ofSize: max(12, fontSize * 0.5), weight: .bold),
                    .kern: max(0.6, fontSize * 0.03),
                    .paragraphStyle: cuePara,
                ], range: r)
            }
            renderedMatch = Int.min
            recolor()
        }

        /// Everything up to the start of the next word counts as spoken, so trailing
        /// punctuation (and the final period) fades along with its word.
        private func boundary(_ m: Int) -> Int {
            let w = controller.words
            guard m >= 0, !w.isEmpty else { return 0 }
            if m + 1 < w.count { return w[m + 1].range.location }
            return textView?.textStorage?.length ?? NSMaxRange(w[w.count - 1].range)
        }

        private func colorWord(_ i: Int, _ m: Int, in storage: NSTextStorage) {
            let w = controller.words
            guard i >= 0, i < w.count else { return }
            storage.addAttribute(.foregroundColor, value: i <= m ? dim : (i == m + 1 ? accent : bright), range: w[i].range)
        }

        /// Spoken words fade back; the next word to say gets an accent.
        private func recolor() {
            guard let storage = textView?.textStorage else { return }
            let m = controller.matchedIndex
            let old = renderedMatch
            storage.beginEditing()
            if old == Int.min {
                storage.addAttribute(.foregroundColor, value: bright, range: NSRange(location: 0, length: storage.length))
                storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: 0, length: boundary(m)))
            } else {
                let a = boundary(old), b = boundary(m)
                storage.addAttribute(.foregroundColor, value: m > old ? dim : bright,
                                     range: NSRange(location: min(a, b), length: abs(a - b)))
                colorWord(old + 1, m, in: storage)
            }
            colorWord(m + 1, m, in: storage)
            // Cues keep their own color: bright ahead of you, faded once passed.
            let b = boundary(m)
            for r in controller.cueRanges where NSMaxRange(r) <= storage.length {
                storage.addAttribute(.foregroundColor, value: r.location < b ? cueDim : cue, range: r)
            }
            storage.endEditing()
            renderedMatch = m
        }

        /// Continuous vertical position for a word: moves through the line as you read across it.
        private func lineY(_ i: Int) -> CGFloat {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return 0 }
            let gr = lm.glyphRange(forCharacterRange: controller.words[i].range, actualCharacterRange: nil)
            let rect = lm.boundingRect(forGlyphRange: gr, in: tc)
            let line = lm.lineFragmentRect(forGlyphAt: gr.location, effectiveRange: nil)
            let used = lm.lineFragmentUsedRect(forGlyphAt: gr.location, effectiveRange: nil)
            let xf = min(max((rect.minX - used.minX) / max(1, used.width), 0), 1)
            return tv.textContainerOrigin.y + line.minY + xf * line.height
        }

        private func y(for pos: Double) -> CGFloat? {
            let n = controller.words.count
            guard n > 0 else { return nil }
            let p = min(max(pos, 0), Double(n - 1))
            let i = Int(p), f = CGFloat(p - Double(i))
            let y0 = lineY(i)
            let y1 = i + 1 < n ? lineY(i + 1) : y0
            return y0 + (y1 - y0) * f
        }

        /// First word whose text reaches the given vertical position (text view coordinates).
        private func wordIndex(atY y: CGFloat) -> Int? {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
            let w = controller.words
            guard !w.isEmpty else { return nil }
            let g = lm.glyphIndex(for: CGPoint(x: 1, y: y - tv.textContainerOrigin.y), in: tc)
            let c = lm.characterIndexForGlyph(at: g)
            return w.firstIndex(where: { NSMaxRange($0.range) > c }) ?? w.count - 1
        }

        /// Tells the tracker which words are readable on screen (inside the fades).
        private func reportVisible(clip: NSClipView, t: TimeInterval) {
            guard t - lastVisibleReport > 0.2 else { return }
            lastVisibleReport = t
            let top = clip.bounds.origin.y, h = clip.bounds.height
            guard let lo = wordIndex(atY: top + h * 0.1), let hi = wordIndex(atY: top + h * 0.9), lo <= hi else {
                controller.setVisible(nil)
                return
            }
            controller.setVisible(lo...hi)
        }

        private func tick() {
            let t = now()
            let dt = min(0.1, t - lastTick)
            lastTick = t
            controller.tick(dt: dt)
            if controller.matchedIndex != renderedMatch { recolor() }

            guard let scroll, let y = y(for: controller.displayPos) else { return }
            let pos = controller.displayPos
            if abs(pos - lastPos) > 0.001 { lastPos = pos; lastPosChange = t }

            let clip = scroll.contentView
            let h = clip.bounds.height
            guard h > 0 else { return }
            reportVisible(clip: clip, t: t)

            // Manual scrolling: hands off while you scroll; when you stop, the word on the
            // reading line becomes your new position, so tracking continues from there.
            if t - scroll.lastUserScroll < 0.6 {
                userScrolling = true
                scrollVelocity = 0
                return
            }
            if userScrolling {
                userScrolling = false
                if let i = wordIndex(atY: clip.bounds.origin.y + h * readingLine) {
                    controller.jump(to: i, snap: true)
                    lastPos = controller.displayPos
                }
            }

            let follow = snapNext || controller.isRunning || t - lastPosChange < 1.0
            guard follow else { scrollVelocity = 0; return }

            let target = y - h * readingLine
            var o = clip.bounds.origin
            if snapNext {
                o.y = target
                scrollVelocity = 0
                snapNext = false
            } else {
                guard abs(target - o.y) > 0.1 || abs(scrollVelocity) > 0.5 else { return }
                var v = Double(scrollVelocity)
                o.y = CGFloat(smoothDamp(Double(o.y), Double(target), &v, smoothTime: 0.18, dt: dt))
                scrollVelocity = CGFloat(v)
            }
            clip.scroll(to: o)
            scroll.reflectScrolledClipView(clip)
        }
    }
}
