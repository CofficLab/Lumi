//
//  MinimapLineRenderer.swift
//  EditorSource
//
//  Created by Khan Winter on 4/10/25.
//

import AppKit
import EditorTextView

final class MinimapLineRenderer: TextLayoutManagerRenderDelegate {
    /// The minimap is ~140pt wide at 1.5pt per glyph, so only the first ~90 glyphs of a logical line are visible.
    /// Capping typesetting to a fixed prefix keeps one logical line to a single fragment and avoids laying out
    /// hundreds of thousands of glyphs for minified single-line files.
    static let maxPreviewLength = 256
    private static let previewLayoutWidth: CGFloat = 16_384

    weak var textView: TextView?

    init(textView: TextView) {
        self.textView = textView
    }

    func prepareForDisplay( // swiftlint:disable:this function_parameter_count
        textLine: TextLine,
        displayData: TextLine.DisplayData,
        range: NSRange,
        stringRef: NSTextStorage,
        markedRanges: MarkedRanges?,
        attachments: [AnyTextAttachment]
    ) {
        let previewRange = NSRange(location: range.location, length: min(range.length, Self.maxPreviewLength))
        let previewAttachments = attachments.filter {
            $0.range.location >= previewRange.location && NSMaxRange($0.range) <= NSMaxRange(previewRange)
        }

        textLine.prepareForDisplay(
            displayData: TextLine.DisplayData(
                maxWidth: Self.previewLayoutWidth,
                lineHeightMultiplier: 1.0,
                estimatedLineHeight: 3.0
            ),
            range: previewRange,
            stringRef: stringRef,
            markedRanges: markedRanges,
            attachments: previewAttachments
        )

        // Make all fragments 2px tall
        textLine.lineFragments.forEach { fragmentPosition in
            let remainingHeight = fragmentPosition.height - 3.0
            if remainingHeight != 0 {
                textLine.lineFragments.update(
                    atOffset: fragmentPosition.range.location,
                    delta: 0,
                    deltaHeight: -remainingHeight
                )
            }
            fragmentPosition.data.height = 2.0
            fragmentPosition.data.scaledHeight = 3.0
        }
    }

    func estimatedLineHeight() -> CGFloat? {
        3.0
    }

    func lineFragmentView(for lineFragment: LineFragment) -> LineFragmentView {
        MinimapLineFragmentView(textStorage: textView?.textStorage)
    }

    func characterXPosition(in lineFragment: LineFragment, for offset: Int) -> CGFloat {
        // Offset is relative to the whole line, the CTLine is too.
        guard let content = lineFragment.contents.first else { return 0.0 }
        switch content.data {
        case .text(let ctLine):
            return 8 + (CGFloat(offset - CTLineGetStringRange(ctLine).location) * 1.5)
        case .attachment:
            return 0.0
        }
    }
}
