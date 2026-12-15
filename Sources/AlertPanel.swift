import Cocoa

@MainActor
enum AlertPanel {
    @MainActor
    private final class ModalDialogController: NSObject, NSWindowDelegate {
        @objc func primaryAction() {
            NSApp.stopModal(withCode: .alertFirstButtonReturn)
        }

        @objc func secondaryAction() {
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
        }

        func windowWillClose(_ notification: Notification) {
            if NSApp.modalWindow === notification.object as? NSWindow {
                NSApp.stopModal(withCode: .cancel)
            }
        }
    }

    @discardableResult
    static func show(
        title: String,
        body: String,
        primaryButtonTitle: String,
        secondaryButtonTitle: String? = nil
    ) -> NSApplication.ModalResponse {
        let controller = ModalDialogController()

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = ""
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = controller

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown

        let titleLabel = NSTextField(wrappingLabelWithString: title)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .boldSystemFont(ofSize: 14)
        titleLabel.alignment = .center
        titleLabel.maximumNumberOfLines = 0

        let bodyLabel = NSTextField(wrappingLabelWithString: body)
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.font = .systemFont(ofSize: 12)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.alignment = .center
        bodyLabel.maximumNumberOfLines = 0

        let primaryButton = NSButton(
            title: primaryButtonTitle,
            target: controller,
            action: #selector(ModalDialogController.primaryAction)
        )
        primaryButton.bezelStyle = .rounded
        primaryButton.controlSize = .large
        primaryButton.keyEquivalent = "\r"

        var arrangedButtons: [NSView] = []
        if let secondaryButtonTitle {
            let secondaryButton = NSButton(
                title: secondaryButtonTitle,
                target: controller,
                action: #selector(ModalDialogController.secondaryAction)
            )
            secondaryButton.bezelStyle = .rounded
            secondaryButton.controlSize = .large
            secondaryButton.keyEquivalent = "\u{1b}"
            arrangedButtons.append(secondaryButton)
        }
        arrangedButtons.append(primaryButton)

        let buttonStack = NSStackView(views: arrangedButtons)
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 10
        buttonStack.distribution = .fillEqually

        container.addSubview(iconView)
        container.addSubview(titleLabel)
        container.addSubview(bodyLabel)
        container.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 360),

            iconView.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            iconView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 64),
            iconView.heightAnchor.constraint(equalToConstant: 64),

            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            titleLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            bodyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            bodyLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            bodyLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            buttonStack.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 18),
            buttonStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            buttonStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            buttonStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])

        panel.contentView = container
        panel.layoutIfNeeded()
        panel.center()
        NSApp.activate(ignoringOtherApps: true)

        let response = withExtendedLifetime(controller) {
            NSApp.runModal(for: panel)
        }
        panel.orderOut(nil)
        return response
    }
}
