import SwiftUI
import CoreGraphics
import AppKit

/// The inline display selector shares the dimensions of the recording switches.
struct RecordingScreenMenu: View {
    let options: [RecordingDisplayOption]
    let selectedID: CGDirectDisplayID?
    let isEnabled: Bool
    let onSelect: (CGDirectDisplayID) -> Void

    private var visibleOptions: [RecordingDisplayOption] {
        Array(options.prefix(3))
    }

    private var selectedOption: RecordingDisplayOption? {
        visibleOptions.first { $0.id == selectedID } ?? visibleOptions.first
    }

    var body: some View {
        if visibleOptions.count > 1 {
            HStack(spacing: 14) {
                Text("Screen")
                    .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    HStack(spacing: 6) {
                        Image(systemName: "display")
                            .font(.system(size: 12))
                            .frame(width: 14)
                            .accessibilityHidden(true)
                        Text(selectedOption?.shortTitle ?? "Screen 1")
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 8)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    RecordingScreenPopUp(options: visibleOptions, selectedID: selectedID,
                                         isEnabled: isEnabled, onSelect: onSelect)
                        .frame(width: 114, height: 30)
                        .disabled(!isEnabled)
                }
                .frame(width: 114, height: 30)
                .foregroundStyle(.black)
                .background(.white, in: RoundedRectangle(cornerRadius: 2))
                .overlay {
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(.black, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .opacity(isEnabled ? 1 : 0.45)
                .help(selectedOption?.title ?? "Screen 1")
            }
            .font(.system(size: 12))
            .foregroundStyle(.black)
            .frame(width: 220, height: 30)
        }
    }
}

/// AppKit owns menu selection while SwiftUI draws the complete, fixed-size control.
/// SwiftUI.Menu converts its label to native menu content and discards its outline.
struct RecordingScreenPopUp: NSViewRepresentable {
    let options: [RecordingDisplayOption]
    let selectedID: CGDirectDisplayID?
    let isEnabled: Bool
    let onSelect: (CGDirectDisplayID) -> Void

    func makeNSView(context: Context) -> Button {
        let button = Button(frame: CGRect(x: 0, y: 0, width: 114, height: 30), pullsDown: false)
        update(button)
        return button
    }

    func updateNSView(_ button: Button, context: Context) { update(button) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Button, context: Context) -> CGSize? {
        CGSize(width: 114, height: 30)
    }

    private func update(_ button: Button) {
        button.configure(options: options, selectedID: selectedID,
                         isEnabled: isEnabled, onSelect: onSelect)
    }

    final class Button: NSPopUpButton {
        private var options: [RecordingDisplayOption] = []
        private var displayedID: CGDirectDisplayID?
        private var onSelect: ((CGDirectDisplayID) -> Void)?

        override var intrinsicContentSize: NSSize { NSSize(width: 114, height: 30) }
        override var alignmentRectInsets: NSEdgeInsets {
            NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        }

        override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
            super.init(frame: buttonFrame, pullsDown: false)
            isBordered = false
            // A transparent button retains native mouse tracking and menu behavior.
            isTransparent = true
            autoenablesItems = false
            font = .systemFont(ofSize: 12)
            target = self
            action = #selector(selectDisplay(_:))
            if let cell = cell as? NSPopUpButtonCell {
                cell.usesItemFromMenu = false
                cell.altersStateOfSelectedItem = false
                cell.arrowPosition = .noArrow
            }
            setAccessibilityLabel("Screen")
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func configure(options: [RecordingDisplayOption], selectedID: CGDirectDisplayID?,
                       isEnabled: Bool, onSelect: @escaping (CGDirectDisplayID) -> Void) {
            let boundedOptions = Array(options.prefix(3))
            self.onSelect = onSelect
            self.isEnabled = isEnabled && boundedOptions.count > 1

            if self.options != boundedOptions {
                self.options = boundedOptions
                let menu = NSMenu()
                menu.autoenablesItems = false
                menu.font = .systemFont(ofSize: 12)
                for option in boundedOptions {
                    let item = NSMenuItem(title: option.title, action: nil, keyEquivalent: "")
                    item.tag = Int(option.id)
                    menu.addItem(item)
                }
                self.menu = menu
            }

            displayedID = boundedOptions.first(where: { $0.id == selectedID })?.id
                ?? boundedOptions.first?.id
            synchronizeSelection()
        }

        @objc private func selectDisplay(_ sender: NSPopUpButton) {
            guard isEnabled,
                  let option = options.first(where: { Int($0.id) == selectedItem?.tag }) else {
                synchronizeSelection()
                return
            }
            guard option.id != displayedID else {
                synchronizeSelection()
                return
            }
            displayedID = option.id
            synchronizeSelection()
            onSelect?(option.id)
        }

        private func synchronizeSelection() {
            let selected = options.first(where: { $0.id == displayedID })
            if let selected {
                selectItem(withTag: Int(selected.id))
            } else {
                select(nil)
            }
            for item in itemArray {
                item.state = item.tag == selected.map({ Int($0.id) }) ? .on : .off
                item.isEnabled = isEnabled
            }
            // This separate cell item supplies the closed title. Changing button.title
            // would alter or insert a menu item and lose a monitor's full real name.
            if let cell = cell as? NSPopUpButtonCell {
                cell.menuItem = NSMenuItem(title: selected?.shortTitle ?? "Screen 1",
                                           action: nil, keyEquivalent: "")
            }
            toolTip = selected?.title
            setAccessibilityValue(selected?.title ?? "Screen 1")
        }
    }
}
