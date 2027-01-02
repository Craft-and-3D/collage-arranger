// The small toolbar by the selected photo or text. Its full panel opens only when asked.

import SwiftUI

struct ItemTools: View {
    @Binding var document: CollageDocument
    var model: WindowModel

    /// Nothing else is going on: no panel, crop, drag or export.
    private var item: Item? {
        guard model.toolsReady, model.open == nil, model.cropping == nil, model.live == nil, !model.dragging, model.busy == nil,
              let id = model.selection, model.itemFrame?.id == id else { return nil }
        return document.collage[id]
    }

    var body: some View {
        if let item, let frame = model.itemFrame?.frame {
            GeometryReader { canvas in
                // Gone, for the keyboard and VoiceOver too, while the item is scrolled out of sight.
                if Beside.tools(.zero, item: frame, page: model.pageFrame, area: BottomBar.area(canvas.size, margin: 2)) != nil {
                    Spot(item: frame, page: model.pageFrame) { tools(item) }
                }
            }
        }
    }

    private func tools(_ item: Item) -> some View {
        let items = document.collage.items, i = items.firstIndex { $0.id == item.id } ?? 0, photo = item.photo
        return HStack(spacing: 0) {
            if let photo {
                button("Crop", "crop", "Crop (⌥⌘C, or double-click the photo)") { model.startCrop(photo) }
                button(photo.caption.isEmpty ? "Add Caption" : "Edit Caption", "captions.bubble", (photo.caption.isEmpty ? "Add a caption" : "Edit the caption") + " (⇧⌘K)") { model.editText(item.id) }
            } else {
                button("Edit Text", "character.cursor.ibeam", "Edit (⌥⌘C, or double-click the text)") { model.editText(item.id) }
            }
            Menu {
                Button("Swap with Previous") { model.swap(by: -1, in: $document) }.disabled(i == 0)
                Button("Swap with Next") { model.swap(by: 1, in: $document) }.disabled(i >= items.count - 1)
            } label: { Image(systemName: "arrow.left.arrow.right") }
                .menuStyle(.button).buttonStyle(ToolbarTextButtonStyle()).menuIndicator(.hidden).fixedSize()
                .disabled(items.count < 2)
                .toolTip("Swap with the one before or after (or drag it onto another)")
                .accessibilityLabel("Swap")
            button("Remove", "trash", "Remove from the collage (⌘⌫)") { document.collage.items.removeAll { $0.id == item.id } }
            if photo != nil {
                Rectangle().fill(Color.primary.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 3).accessibilityHidden(true)
                button("More", "ellipsis", "Size, sharpness and caption style (⌘I)") { model.open = .photo }
            }
        }
        .frame(height: 28)
        .padding(4)
        .background(Color.floatingSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .floatingBorder(11)
        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        // A click between the buttons isn't a click on the photo under them.
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityLabel(photo == nil ? "Text tools" : "Photo tools")
    }

    private func button(_ name: String, _ symbol: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(name, systemImage: symbol).labelStyle(.iconOnly) }
            .buttonStyle(ToolbarTextButtonStyle()).focusEffectDisabled().toolTip(tip)
    }

    /// Fills the canvas and puts the toolbar by the item.
    private struct Spot: Layout {
        let item, page: CGRect
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            guard let tools = subviews.first else { return }
            let size = tools.sizeThatFits(.unspecified)
            let at = Beside.tools(size, item: item, page: page, area: BottomBar.area(bounds.size, margin: 2)) ?? .zero
            tools.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: ProposedViewSize(size))
        }
    }
}
