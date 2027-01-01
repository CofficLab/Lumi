//
//  MinimapLineFragmentView.swift
//  EditorSource
//
//  Created by Khan Winter on 4/10/25.
//

import AppKit
import EditorTextView

/// A custom line fragment view for the minimap.
///
/// Instead of drawing line contents, this view calculates a series of bubbles or 'runs' to draw to represent the text
/// in the line fragment.
///
/// Runs are calculated when the view's fragment is set, and cached until invalidated, and all whitespace
/// characters are ignored.
final class MinimapLineFragmentView: LineFragmentView {
    /// A cached drawing run with its frame and CGColor resolved once so draw passes stay allocation-light.
    struct Run {
        let rect: CGRect
        let cgColor: CGColor
    }

    /// A 140pt-wide minimap shows at most ~90 non-overlapping 1.5pt runs horizontally; 256 also covers a full
    /// 256-character preview fragment without dropping any run while bounding direct callers on huge fragments.
    static let maxDrawingRuns = 256

    private weak var textStorage: NSTextStorage?
    private(set) var drawingRuns: [Run] = []

    init(textStorage: NSTextStorage?) {
        self.textStorage = textStorage
        super.init(frame: .zero)
    }

    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Prepare the view for reuse, clearing cached drawing runs.
    override func prepareForReuse() {
        super.prepareForReuse()
        drawingRuns.removeAll()
    }

    /// Set the new line fragment, and calculate drawing runs for drawing the fragment in the view.
    /// - Parameter newFragment: The new fragment to use.
    override func setLineFragment(_ newFragment: LineFragment, fragmentRange: NSRange, renderer: LineFragmentRenderer) {
        super.setLineFragment(newFragment, fragmentRange: fragmentRange, renderer: renderer)
        drawingRuns.removeAll(keepingCapacity: true)
        guard let textStorage else { return }
        let fragmentRange = newFragment.documentRange

        // Create the drawing runs using attribute information
        var position = fragmentRange.location

        for contentRun in newFragment.contents {
            switch contentRun.data {
            case .text:
                addDrawingRunsUntil(
                    max: position + contentRun.length,
                    position: &position,
                    textStorage: textStorage,
                    fragmentRange: fragmentRange
                )
            case .attachment(let attachment):
                position += attachment.range.length
                appendDrawingRun(
                    color: .clear,
                    range: NSRange(location: position, length: contentRun.length),
                    fragmentRange: fragmentRange
                )
            }
        }
    }

    private func addDrawingRunsUntil(
        max: Int,
        position: inout Int,
        textStorage: NSTextStorage,
        fragmentRange: NSRange
    ) {
        let nsString = textStorage.string as NSString
        while position < max, drawingRuns.count < Self.maxDrawingRuns {
            var longestRange: NSRange = .notFound
            defer { position = longestRange.max }

            guard let foregroundColor = textStorage.attribute(
                .foregroundColor,
                at: position,
                longestEffectiveRange: &longestRange,
                in: NSRange(start: position, end: max)
            ) as? NSColor else {
                continue
            }

            // Now that we have the foreground color for drawing, filter our runs to only include non-whitespace
            // characters
            var range: NSRange = .notFound
            for idx in longestRange.location..<longestRange.max {
                guard drawingRuns.count < Self.maxDrawingRuns else { break }
                let char = nsString.character(at: idx)
                if let scalar = UnicodeScalar(char), CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    // Whitespace
                    if range != .notFound {
                        appendDrawingRun(color: foregroundColor, range: range, fragmentRange: fragmentRange)
                        range = .notFound
                    }
                } else {
                    // Not whitespace
                    if range == .notFound {
                        range = NSRange(location: idx, length: 1)
                    } else {
                        range = NSRange(start: range.location, end: idx + 1)
                    }
                }
            }

            if range != .notFound {
                appendDrawingRun(color: foregroundColor, range: range, fragmentRange: fragmentRange)
            }
        }
    }

    /// Appends a new drawing run to the list.
    /// - Parameters:
    ///   - color: The color of the run, will have opacity applied by this method.
    ///   - range: The range, relative to the document. Will be normalized to the fragment by this method.
    private func appendDrawingRun(color: NSColor, range: NSRange, fragmentRange: NSRange) {
        guard drawingRuns.count < Self.maxDrawingRuns else { return }
        let relativeLocation = CGFloat(range.location - fragmentRange.location)
        let rect = CGRect(
            x: 8 + (relativeLocation * 1.5),
            y: 0.25,
            width: CGFloat(range.length) * 1.5,
            height: 2.0
        ).pixelAligned
        drawingRuns.append(
            Run(
                rect: rect,
                cgColor: color.withAlphaComponent(0.4).cgColor
            )
        )
    }

    /// Draw our cached drawing runs in the current graphics context.
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        context.saveGState()
        for run in drawingRuns where run.rect.intersects(dirtyRect) {
            context.setFillColor(run.cgColor)
            context.fill(run.rect)
        }

        context.restoreGState()
    }
}
