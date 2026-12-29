import Foundation

/// Semantic slots are measured once; content, backdrop and native hosts use these bounds.
struct FeedbackContentLayout: Equatable {
    enum HeaderArrangement { case inline, stacked }
    enum HeaderPlacement { case aboveControl, insideControl }
    struct Slots: OptionSet {
        let rawValue: Int
        static let title = Self(rawValue: 1 << 0)
        static let readout = Self(rawValue: 1 << 1)
        static let accessory = Self(rawValue: 1 << 2)
    }
    static let outerInset: CGFloat = 8
    static let rowHeight: CGFloat = 32
    static let spacing: CGFloat = 8

    static func headerHeight(arrangement: HeaderArrangement, slots: Slots = [.title, .readout]) -> CGFloat {
        let title = slots.contains(.title), readout = slots.contains(.readout)
        let rows = arrangement == .stacked ? (title ? 1 : 0) + (readout ? 1 : 0) : (title || readout ? 1 : 0)
        return CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * spacing
    }

    let contentSize: CGSize
    let controlFrame: CGRect
    let interactionAnchor: CGPoint
    let arrangement: HeaderArrangement
    let titleFrame: CGRect?
    let readoutFrame: CGRect?
    let accessoryFrame: CGRect?
    let occupiedBounds: CGRect

    func component(focusEnabled: Bool = true) -> FeedbackComponentLayout {
        .init(contentSize: contentSize, bodyFrame: controlFrame, interactionAnchor: interactionAnchor,
              focusReference: focusEnabled ? occupiedBounds : nil)
    }

    init(contentSize: CGSize, controlFrame: CGRect, interactionAnchor: CGPoint,
         arrangement: HeaderArrangement, slots: Slots = [.title, .readout],
         placement: HeaderPlacement = .aboveControl, headerInset: CGFloat = 16,
         accessoryHeight: CGFloat = rowHeight) {
        self.controlFrame = controlFrame
        self.interactionAnchor = interactionAnchor
        self.arrangement = arrangement
        let title = slots.contains(.title), readout = slots.contains(.readout)
        let headerHeight = Self.headerHeight(arrangement: arrangement, slots: slots)
        let header = CGRect(x: placement == .insideControl ? controlFrame.minX + headerInset : Self.outerInset + headerInset,
                            y: placement == .insideControl ? controlFrame.minY + 12 : controlFrame.minY - Self.spacing - headerHeight,
                            width: max(0, (placement == .insideControl ? controlFrame.width : contentSize.width - Self.outerInset * 2) - headerInset * 2),
                            height: headerHeight)
        if arrangement == .stacked {
            titleFrame = title ? CGRect(x: header.minX, y: header.minY, width: header.width, height: Self.rowHeight) : nil
            readoutFrame = readout ? CGRect(x: header.minX, y: header.minY + (title ? Self.rowHeight + Self.spacing : 0),
                                           width: header.width, height: Self.rowHeight) : nil
        } else {
            let readoutWidth = title && readout ? min(96, max(0, (header.width - Self.spacing) / 2)) : header.width
            titleFrame = title ? CGRect(x: header.minX, y: header.minY,
                width: readout ? max(0, header.width - readoutWidth - Self.spacing) : header.width, height: Self.rowHeight) : nil
            readoutFrame = readout ? CGRect(x: header.maxX - readoutWidth, y: header.minY,
                                            width: readoutWidth, height: Self.rowHeight) : nil
        }
        accessoryFrame = slots.contains(.accessory) && accessoryHeight > 0
            ? CGRect(x: Self.outerInset, y: controlFrame.maxY + Self.spacing, width: max(0, contentSize.width - Self.outerInset * 2), height: accessoryHeight) : nil
        occupiedBounds = [titleFrame, readoutFrame, accessoryFrame].compactMap { $0 }.reduce(controlFrame) { $0.union($1) }
        self.contentSize = CGSize(width: max(contentSize.width, occupiedBounds.maxX + Self.outerInset),
                                  height: max(contentSize.height, occupiedBounds.maxY + Self.outerInset))
    }
}

